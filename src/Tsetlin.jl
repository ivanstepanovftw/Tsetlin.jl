module Tsetlin

export TMInput, TMClassifier, train!, predict, accuracy, save, load, benchmark, compile, literals_sum, booleanize, unzip

using Dates
using Random
using Base.Threads
using Serialization
using Printf: @printf

Base.exit_on_sigint(false)

unzip(a) = (getfield.(a, x) for x in fieldnames(eltype(a)))
booleanize(x, ts...) = TMInput(vec(vec(x) .> reshape([ts...], 1, :)))

# --- TMInput ---
abstract type AbstractTMInput <: AbstractVector{Bool} end

mutable struct TMInput <: AbstractTMInput
    const chunks::Memory{UInt64}
    const len::Int64

    function TMInput(x::AbstractArray{Bool})
        len = length(x)
        num_chunks = ceil(Int, len / 64)
        chunks = Memory{UInt64}(undef, num_chunks)
        fill!(chunks, 0)
        @inbounds for i in 1:len
            if x[i]
                chunks[(i-1)>>>6 + 1] |= (one(UInt64) << ((i-1) & 63))
            end
        end
        return new(chunks, len)
    end
    TMInput(x::AbstractArray{UInt64}, len::Int64) = new(copy(x), len)
end

Base.IndexStyle(::Type{<:TMInput}) = IndexLinear()
Base.size(x::TMInput)::Tuple{Int64} = (x.len,)
@inline function Base.getindex(x::TMInput, i::Int)::Bool
    @boundscheck checkbounds(x, i)
    @inbounds return (x.chunks[(i-1)>>>6 + 1] >> ((i-1) & 63)) & 1 == 1
end

# --- Hierarchical Tsetlin Machine Structure ---

const RF_DIM = 2
const IA_DIM = 2
const INF_DIM = 2
const LA_DIM = 10

mutable struct HTMTeam{ST <: Integer}
    const clauses_num::Int
    const threshold::Int
    const lf::Int
    const state_thr::ST
    const L::Int

    states::Array{ST, 6}
    inc_masks::Array{UInt64, 5}
    inc_neg_masks::Array{UInt64, 5}
    clause_weights::Vector{Int8} # Explicit weights (-1 or 1)

    needs_mask_update::Bool

    # Scratchpads (Thread-local buffers pre-allocated)
    input_chunks::Array{UInt64, 3}
    comp_out::Array{Int8, 6}
    leaf_sums::Array{Int32, 5}
    int_prods::Array{Int32, 4}
    int_sums::Array{Int32, 3}
    clause_out::Array{Int32, 2}

    function HTMTeam{ST}(features::Int, clauses_num::Int, threshold::Int, state_num::Int, L::Int) where ST
        lf = div(features, RF_DIM * INF_DIM)
        states = Array{ST, 6}(undef, lf * 2, LA_DIM, INF_DIM, IA_DIM, RF_DIM, clauses_num)

        # Initialize to state_num (Excluded boundary)
        fill!(states, ST(state_num))

        # Initialize a few random includes to break symmetry (Critical for training start)
        for i in 1:clauses_num, j in 1:RF_DIM, k in 1:IA_DIM, l in 1:INF_DIM, m in 1:LA_DIM
            for _ in 1:2
                n = rand(1:lf)
                type = rand() < 0.5 ? 0 : lf
                states[n + type, m, l, k, j, i] = ST(state_num + 1)
            end
        end

        # Initialize alternating weights (Standard Tsetlin)
        weights = Vector{Int8}(undef, clauses_num)
        for i in 1:clauses_num
            weights[i] = iseven(i) ? 1 : -1
        end

        nt = 1024 # Max thread ID capacity
        new{ST}(clauses_num, threshold, lf, ST(state_num), L,
            states,
            zeros(UInt64, LA_DIM, INF_DIM, IA_DIM, RF_DIM, clauses_num),
            zeros(UInt64, LA_DIM, INF_DIM, IA_DIM, RF_DIM, clauses_num),
            weights,
            true,
            zeros(UInt64, nt, RF_DIM, INF_DIM),
            zeros(Int8, nt, LA_DIM, INF_DIM, IA_DIM, RF_DIM, clauses_num),
            zeros(Int32, nt, INF_DIM, IA_DIM, RF_DIM, clauses_num),
            zeros(Int32, nt, IA_DIM, RF_DIM, clauses_num),
            zeros(Int32, nt, RF_DIM, clauses_num),
            zeros(Int32, nt, clauses_num))
    end
end

function prepare_masks!(tm::HTMTeam)
    !tm.needs_mask_update && return
    lf, thr = tm.lf, tm.state_thr
    @inbounds for i in 1:tm.clauses_num, j in 1:RF_DIM, k in 1:IA_DIM, l in 1:INF_DIM, m in 1:LA_DIM
        m_inc, m_neg = zero(UInt64), zero(UInt64)
        # Fast loop to build bitmasks
        @simd for n in 1:lf
            if tm.states[n, m, l, k, j, i] > thr; m_inc |= (one(UInt64) << (n-1)); end
            if tm.states[n+lf, m, l, k, j, i] > thr; m_neg |= (one(UInt64) << (n-1)); end
        end
        tm.inc_masks[m, l, k, j, i] = m_inc
        tm.inc_neg_masks[m, l, k, j, i] = m_neg
    end
    tm.needs_mask_update = false
end

@inline function calculate_output!(tm::HTMTeam, x::TMInput, tid::Int)
    lf = tm.lf
    # Extract input chunks
    @inbounds for j in 1:RF_DIM, l in 1:INF_DIM
        base, chunk = (j-1)*INF_DIM*lf + (l-1)*lf, zero(UInt64)
        @simd for n in 1:lf
            if x[base + n]; chunk |= (one(UInt64) << (n-1)); end
        end
        tm.input_chunks[tid, j, l] = chunk
    end

    # Calculate clause outputs
    @inbounds for i in 1:tm.clauses_num
        tm.clause_out[tid, i] = 1
        for j in 1:RF_DIM
            tm.int_sums[tid, j, i] = 0
            for k in 1:IA_DIM
                tm.int_prods[tid, k, j, i] = 1
                for l in 1:INF_DIM
                    tm.leaf_sums[tid, l, k, j, i] = 0
                    xb, nxb = tm.input_chunks[tid, j, l], ~tm.input_chunks[tid, j, l]
                    for m in 1:LA_DIM
                        mi, mn = tm.inc_masks[m,l,k,j,i], tm.inc_neg_masks[m,l,k,j,i]
                        # Bitwise matching: if (IncMask AND NOT Input) OR (NegMask AND Input) -> Mismatch
                        out = ((mi & nxb) | (mn & xb)) == 0 ? Int8(1) : Int8(0)
                        tm.comp_out[tid, m, l, k, j, i] = out
                        tm.leaf_sums[tid, l, k, j, i] += out
                    end
                    tm.int_prods[tid, k, j, i] *= tm.leaf_sums[tid, l, k, j, i]
                end
                tm.int_sums[tid, j, i] += tm.int_prods[tid, k, j, i]
            end
            tm.clause_out[tid, i] *= tm.int_sums[tid, j, i]
        end
    end
end

mutable struct TMClassifier{CT, TMType}
    classes_num::Int; clauses_num::Int; T::Int; S::Float64
    s::Int; L::Int; LF::Int; state_max::Int; include_limit::Int
    const clauses::TMType
    function TMClassifier(x::TMInput, Y::Vector, clauses_num::Int, T::Int, S::Number; states_num::Int=100, L::Int=0, kwargs...)
        CT = typeof(first(Y)); ST = UInt16
        actual_L = L == 0 ? 30 : L
        if length(unique(Y)) <= 2 && (CT <: Integer || CT == Bool)
            cl = HTMTeam{ST}(x.len, clauses_num, T, states_num, actual_L)
            return new{CT, typeof(cl)}(2, clauses_num, T, Float64(S), 0, actual_L, 0, states_num*2, 0, cl)
        else
            d = Dict{CT, HTMTeam{ST}}()
            for cls in unique(Y); d[cls] = HTMTeam{ST}(x.len, clauses_num, T, states_num, actual_L); end
            return new{CT, typeof(d)}(length(d), clauses_num, T, Float64(S), 0, actual_L, 0, states_num*2, 0, d)
        end
    end
end

# --- Training Logic (Ported from Zig fit()) ---

function type_i_feedback!(tm::HTMTeam{ST}, x::TMInput, i, j, k, l, m, s::Float64, tid::Int) where ST
    # If Clause Output is 0 (Inactive) OR component is 0
    inactive = (tm.clause_out[tid, i] == 0) || (tm.int_prods[tid, k, j, i] == 0) || (tm.comp_out[tid, m, l, k, j, i] == 0)

    lf = tm.lf
    base = (j-1)*INF_DIM*lf + (l-1)*lf

    if inactive
        # Target is 1, but Clause is 0.
        # Zig Strategy: "Random Forget" (Stochastic Noise).
        # We aggressively decay states to bring the clause back to "Wildcard" status.
        # This prevents dead clauses in 10-class problems.
        inv_s = 1.0 / s
        @inbounds @simd for n in 1:lf
            if tm.states[n,m,l,k,j,i] > 1 && rand() < inv_s
                 tm.states[n,m,l,k,j,i] -= ST(1)
                 tm.needs_mask_update = true
            end
            if tm.states[n+lf,m,l,k,j,i] > 1 && rand() < inv_s
                 tm.states[n+lf,m,l,k,j,i] -= ST(1)
                 tm.needs_mask_update = true
            end
        end
    else
        # Target is 1, Clause is 1 (Active). Refine.
        # Type Ia (Reinforce Include) and Type Ib (Weaken Exclude)
        cnt = count_ones(tm.inc_masks[m,l,k,j,i]) + count_ones(tm.inc_neg_masks[m,l,k,j,i])
        # Heuristic: if literal count is high, increase decay probability
        inv_s = (cnt > tm.L ? 2.0 : 1.0) / s
        boost_p = (s - 1.0) / s
        max_s = ST(tm.state_thr * 2)

        @inbounds @simd for n in 1:lf
            if x[base+n] # Input Feature Present
                if tm.states[n,m,l,k,j,i] < max_s && rand() < boost_p
                    tm.states[n,m,l,k,j,i] += ST(1)
                    tm.needs_mask_update = true
                end
                if tm.states[n+lf,m,l,k,j,i] > 1 && rand() < inv_s
                    tm.states[n+lf,m,l,k,j,i] -= ST(1)
                    tm.needs_mask_update = true
                end
            else # Input Feature Absent
                if tm.states[n,m,l,k,j,i] > 1 && rand() < inv_s
                    tm.states[n,m,l,k,j,i] -= ST(1)
                    tm.needs_mask_update = true
                end
                if tm.states[n+lf,m,l,k,j,i] < max_s && rand() < boost_p
                    tm.states[n+lf,m,l,k,j,i] += ST(1)
                    tm.needs_mask_update = true
                end
            end
        end
    end
end

function type_ii_feedback!(tm::HTMTeam{ST}, x::TMInput, i, j, k, l, m, tid::Int) where ST
    # Target is 0, but Clause is 1 (False Positive).
    # We introduce Excludes (increment states) to kill the clause output.
    if tm.clause_out[tid, i] > 0 && tm.int_prods[tid, k, j, i] > 0 && tm.comp_out[tid, m, l, k, j, i] == 1
        lf = tm.lf
        base = (j-1)*INF_DIM*lf + (l-1)*lf
        max_s, thr = ST(tm.state_thr * 2), tm.state_thr

        @inbounds @simd for n in 1:lf
            # If literal is NOT in input, exclude it (make it required)
            if !x[base+n] && tm.states[n,m,l,k,j,i] <= thr
                 tm.states[n,m,l,k,j,i] += ST(1)
                 tm.needs_mask_update = true
            end
            # If negated literal IS in input (original feature 0), exclude it
            if x[base+n] && tm.states[n+lf,m,l,k,j,i] <= thr
                 tm.states[n+lf,m,l,k,j,i] += ST(1)
                 tm.needs_mask_update = true
            end
        end
    end
end

function train_single!(tm::HTMTeam, x::TMInput, target_y::Int, s::Float64)
    prepare_masks!(tm)
    tid = threadid()
    calculate_output!(tm, x, tid)

    # Sum votes
    T = tm.threshold
    class_sum = 0
    @inbounds for i in 1:tm.clauses_num
        class_sum += tm.clause_out[tid, i] * tm.clause_weights[i]
    end

    # Gradient-based Training (Matches Zig logic)
    # Target Vote: T if Class 1, -T if Class 0
    target_val = (target_y == 1) ? T : -T

    # Clamped Vote
    clamped_sum = clamp(class_sum, -T, T)

    # Error / Gradient
    error = target_val - clamped_sum

    # Probabilistic Update based on Error Magnitude
    # If error is 0, prob is 0. If error is 2T, prob is 1.0.
    prob = abs(error) / (2.0 * T)

    # Loop Clauses
    @inbounds for i in 1:tm.clauses_num
        # Coin flip per clause (or use global check, effectively same for Tsetlin)
        rand() > prob && continue

        w = tm.clause_weights[i]

        # Determine Feedback Type:
        # We want to move the sum in the direction of the error.
        # If Error is positive (We need more votes), and Clause Weight is positive -> Type I
        # If Error is positive, and Clause Weight is negative -> Type II (suppress negative voter)

        direction = sign(error)

        if direction * w > 0
            # Type I Feedback (Boost)
            for j in 1:RF_DIM, k in 1:IA_DIM, l in 1:INF_DIM, m in 1:LA_DIM
                type_i_feedback!(tm, x, i, j, k, l, m, s, tid)
            end
        elseif direction * w < 0
            # Type II Feedback (Suppress)
            for j in 1:RF_DIM, k in 1:IA_DIM, l in 1:INF_DIM, m in 1:LA_DIM
                type_ii_feedback!(tm, x, i, j, k, l, m, tid)
            end
        end
    end
end

# --- API ---

function score_team(tm::HTMTeam, x::TMInput)
    prepare_masks!(tm)
    tid = threadid()
    calculate_output!(tm, x, tid)
    res = 0
    @inbounds for i in 1:tm.clauses_num
        res += tm.clause_out[tid, i] * tm.clause_weights[i]
    end
    return res
end

predict(tm::TMClassifier{CT, HTMTeam{ST}}, x::TMInput) where {CT, ST} = score_team(tm.clauses, x) > 0

function predict(tm::TMClassifier{CT, Dict{CT, HTMTeam{ST}}}, x::TMInput) where {CT, ST}
    b_s, b_c = typemin(Int), first(keys(tm.clauses))
    for (cls, m) in tm.clauses
        s = score_team(m, x)
        if s > b_s; b_s, b_c = s, cls; end
    end
    return b_c
end

function predict(tm::TMClassifier{CT}, X::Vector{TMInput}; kwargs...) where CT
    predicted = Vector{CT}(undef, length(X))
    @threads for i in eachindex(X); predicted[i] = predict(tm, X[i]); end
    return predicted
end

train!(tm::TMClassifier{CT, HTMTeam{ST}}, x::TMInput, y) where {CT, ST} = train_single!(tm.clauses, x, Int(y), tm.S)

function train!(tm::TMClassifier{CT, Dict{CT, HTMTeam{ST}}}, x::TMInput, y) where {CT, ST}
    # Thread-Safe Parallel Class Training
    # Process all classes for the current example in parallel
    cl = collect(tm.clauses)
    @threads for i in eachindex(cl)
        (cls, machine) = cl[i]
        tgt = (cls == y) ? 1 : 0
        train_single!(machine, x, tgt, tm.S)
    end
end

function train!(tm::TMClassifier, x_tr, y_tr, x_te, y_te, epochs; shuffle=true, verbose=1, kwargs...)
    best_acc = 0.0
    for e in 1:epochs
        tr_time = @elapsed begin
            p = shuffle ? randperm(length(y_tr)) : eachindex(y_tr)
            # Sequential Example Processing (Required for safety)
            # Parallelism happens inside train! over classes.
            for i in p
                train!(tm, x_tr[i], y_tr[i])
            end
        end
        preds = predict(tm, x_te)
        acc = sum(preds .== y_te) / length(y_te)
        best_acc = max(best_acc, acc)
        if verbose > 0
            @printf("Epoch %d: Acc: %.2f%% (Best: %.2f%%) Time: %.2fs\n", e, acc*100, best_acc*100, tr_time)
        end
    end
end

accuracy(p, y) = sum(p .== y) / length(y)
save(tm, f) = open(f, "w") do s; serialize(s, tm); end
load(f) = open(f, "r") do s; deserialize(s); end
compile(tm) = tm
literals_sum(tm::HTMTeam) = count(x -> x > tm.state_thr, tm.states)
literals_sum(tm::TMClassifier{CT, HTMTeam{ST}}) where {CT, ST} = literals_sum(tm.clauses)
literals_sum(tm::TMClassifier{CT, Dict{CT, HTMTeam{ST}}}) where {CT, ST} = sum(literals_sum(c) for c in values(tm.clauses))
benchmark(tm, X, Y, l; warmup=true, kwargs...) = (warmup && predict(tm, X[1:1]); t=@elapsed(for _ in 1:l; predict(tm, X); end); @printf("%.1f preds/sec\n", (length(X)*l)/t))

end