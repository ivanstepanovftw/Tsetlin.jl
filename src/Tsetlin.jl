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

    states::Array{ST, 6}
    inc_masks::Array{UInt64, 5}
    inc_neg_masks::Array{UInt64, 5}

    # Флаг для предотвращения лишних пересчетов масок
    needs_mask_update::Bool

    # Scratchpads
    input_chunks::Array{UInt64, 3}
    comp_out::Array{Int8, 6}
    leaf_sums::Array{Int32, 5}
    int_prods::Array{Int32, 4}
    int_sums::Array{Int32, 3}
    clause_out::Array{Int32, 2}

    function HTMTeam{ST}(features::Int, clauses_num::Int, threshold::Int, state_num::Int) where ST
        lf = div(features, RF_DIM * INF_DIM)
        states = Array{ST, 6}(undef, lf * 2, LA_DIM, INF_DIM, IA_DIM, RF_DIM, clauses_num)

        # Строгая инициализация (Pair-wise) как в C
        for i in 1:clauses_num, j in 1:RF_DIM, k in 1:IA_DIM, l in 1:INF_DIM, m in 1:LA_DIM, n in 1:lf
            if rand() < 0.5
                states[n, m, l, k, j, i] = ST(state_num)
                states[n + lf, m, l, k, j, i] = ST(state_num + 1)
            else
                states[n, m, l, k, j, i] = ST(state_num + 1)
                states[n + lf, m, l, k, j, i] = ST(state_num)
            end
        end

        nt = 1024
        new{ST}(clauses_num, threshold, lf, ST(state_num),
            states,
            zeros(UInt64, LA_DIM, INF_DIM, IA_DIM, RF_DIM, clauses_num),
            zeros(UInt64, LA_DIM, INF_DIM, IA_DIM, RF_DIM, clauses_num),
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
        for n in 1:lf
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
    @inbounds for j in 1:RF_DIM, l in 1:INF_DIM
        base, chunk = (j-1)*INF_DIM*lf + (l-1)*lf, zero(UInt64)
        for n in 1:lf; if x[base + n]; chunk |= (one(UInt64) << (n-1)); end; end
        tm.input_chunks[tid, j, l] = chunk
    end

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
                        out = ((tm.inc_masks[m,l,k,j,i] & nxb) | (tm.inc_neg_masks[m,l,k,j,i] & xb)) == 0 ? Int8(1) : Int8(0)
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

# --- Classifier ---

mutable struct TMClassifier{CT, TMType}
    classes_num::Int; clauses_num::Int; T::Int; S::Float64
    s::Int; L::Int; LF::Int; state_max::Int; include_limit::Int
    const clauses::TMType
    function TMClassifier(x::TMInput, Y::Vector, clauses_num::Int, T::Int, S::Number; states_num::Int=100, kwargs...)
        CT = typeof(first(Y)); ST = UInt16
        
        # Pull values from kwargs if they exist, otherwise use defaults
        L = get(kwargs, :L, 0)
        LF = get(kwargs, :LF, 0)
        include_limit = get(kwargs, :include_limit, 0)
        state_max = states_num - 1
        s = round(Int, length(x) / S) # Legacy s calculation
        if length(unique(Y)) <= 2 && (CT <: Integer || CT == Bool)
            cl = HTMTeam{ST}(x.len, clauses_num, T, states_num)
            return new{CT, typeof(cl)}(2, clauses_num, T, Float64(S), s, L, LF, state_max, include_limit, cl)
        else
            d = Dict{CT, HTMTeam{ST}}()
            for cls in unique(Y); d[cls] = HTMTeam{ST}(x.len, clauses_num, T, states_num); end
            return new{CT, typeof(d)}(length(d), clauses_num, T, Float64(S), s, L, LF, state_max, include_limit, d)
        end
    end
end

# --- Training Logic ---

function type_i_feedback!(tm::HTMTeam{ST}, x::TMInput, i, j, k, l, m, s::Float64, tid::Int) where ST
    pf = (tm.clause_out[tid, i] == 0) || (tm.int_prods[tid, k, j, i] == 0) || (tm.comp_out[tid, m, l, k, j, i] == 0)
    lf = tm.lf; base = (j-1)*INF_DIM*lf + (l-1)*lf
    inv_s, boost_p, max_s = 1.0/s, (s-1.0)/s, ST(tm.state_thr * 2)

    @inbounds for n in 1:lf
        if pf
            if tm.states[n,m,l,k,j,i] > 1 && rand() < inv_s; tm.states[n,m,l,k,j,i] -= ST(1); tm.needs_mask_update = true; end
            if tm.states[n+lf,m,l,k,j,i] > 1 && rand() < inv_s; tm.states[n+lf,m,l,k,j,i] -= ST(1); tm.needs_mask_update = true; end
        else
            if x[base+n]
                if tm.states[n,m,l,k,j,i] < max_s && rand() < boost_p; tm.states[n,m,l,k,j,i] += ST(1); tm.needs_mask_update = true; end
                if tm.states[n+lf,m,l,k,j,i] > 1 && rand() < inv_s; tm.states[n+lf,m,l,k,j,i] -= ST(1); tm.needs_mask_update = true; end
            else
                if tm.states[n,m,l,k,j,i] > 1 && rand() < inv_s; tm.states[n,m,l,k,j,i] -= ST(1); tm.needs_mask_update = true; end
                if tm.states[n+lf,m,l,k,j,i] < max_s && rand() < boost_p; tm.states[n+lf,m,l,k,j,i] += ST(1); tm.needs_mask_update = true; end
            end
        end
    end
end

function type_ii_feedback!(tm::HTMTeam{ST}, x::TMInput, i, j, k, l, m, tid::Int) where ST
    if tm.clause_out[tid, i] > 0 && tm.int_prods[tid, k, j, i] > 0 && tm.comp_out[tid, m, l, k, j, i] == 1
        lf = tm.lf; base = (j-1)*INF_DIM*lf + (l-1)*lf
        max_s, thr = ST(tm.state_thr * 2), tm.state_thr
        @inbounds for n in 1:lf
            if tm.states[n,m,l,k,j,i] <= thr && !x[base+n] && tm.states[n,m,l,k,j,i] < max_s; tm.states[n,m,l,k,j,i] += ST(1); tm.needs_mask_update = true; end
            if tm.states[n+lf,m,l,k,j,i] <= thr && x[base+n] && tm.states[n+lf,m,l,k,j,i] < max_s; tm.states[n+lf,m,l,k,j,i] += ST(1); tm.needs_mask_update = true; end
        end
    end
end

function train_single!(tm::HTMTeam, x::TMInput, target::Int, s::Float64)
    prepare_masks!(tm)
    tid = threadid(); calculate_output!(tm, x, tid)
    T, class_sum = tm.threshold, 0
    @inbounds for i in 1:tm.clauses_num; class_sum += tm.clause_out[tid, i] * (1 - 2*((i-1)&1)); end
    prob = (T + (1 - 2*target)*clamp(class_sum, -T, T)) / (2.0 * T)

    @inbounds for i in 1:tm.clauses_num
        rand() > prob && continue
        dir = (2*target - 1) * (1 - 2*((i-1)&1))
        for j in 1:RF_DIM, k in 1:IA_DIM, l in 1:INF_DIM, m in 1:LA_DIM
            if dir > 0; type_i_feedback!(tm, x, i, j, k, l, m, s, tid)
            elseif dir < 0; type_ii_feedback!(tm, x, i, j, k, l, m, tid); end
        end
    end
end

# --- Interface ---

function score_team(tm::HTMTeam, x::TMInput)
    prepare_masks!(tm)
    tid = threadid(); calculate_output!(tm, x, tid)
    res = 0
    @inbounds for i in 1:tm.clauses_num; res += tm.clause_out[tid, i] * (1 - 2*((i-1)&1)); end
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
    @threads for i in eachindex(X)
        predicted[i] = predict(tm, X[i])
    end
    return predicted
end

train!(tm::TMClassifier{CT, HTMTeam{ST}}, x::TMInput, y) where {CT, ST} = train_single!(tm.clauses, x, Int(y), tm.S)

function train!(tm::TMClassifier{CT, Dict{CT, HTMTeam{ST}}}, x::TMInput, y) where {CT, ST}
    train_single!(tm.clauses[y], x, 1, tm.S)
    nc = rand(keys(tm.clauses)); while nc == y; nc = rand(keys(tm.clauses)); end
    train_single!(tm.clauses[nc], x, 0, tm.S)
end

function train!(tm::TMClassifier{CT}, x_train::Vector{TMInput}, y_train::Vector{CT}, x_test::Vector{TMInput}, y_test::Vector{CT}, epochs::Int; shuffle::Bool=true, verbose::Int=1, best_tms_size::Int=0, kwargs...) where CT
    best_acc::Float64 = 0.0
    best_tms = Tuple{TMClassifier, Float64}[]
    
    if verbose > 0
        println("\nStarting training for $epochs epochs...")
    end

    for e in 1:epochs
        training_time = @elapsed begin
            p = shuffle ? randperm(length(y_train)) : eachindex(y_train)
            @threads for i in p
                train!(tm, x_train[i], y_train[i])
            end
        end
        
        testing_time = @elapsed begin
            preds = predict(tm, x_test)
            acc = accuracy(preds, y_test)
        end
        
        if acc > best_acc
            best_acc = acc
        end
        
        if best_tms_size > 0
            push!(best_tms, (deepcopy(tm), acc))
            sort!(best_tms, by=last, rev=true)
            if length(best_tms) > best_tms_size
                pop!(best_tms)
            end
        end

        if verbose > 0
            @printf("#%d  Accuracy: %.2f%%  Best: %.2f%%  Training: %.3fs  Testing: %.3fs\n", e, acc * 100, best_acc * 100, training_time, testing_time)
        end
        
        acc >= 1.0 && break
    end
    return best_tms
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