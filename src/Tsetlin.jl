module Tsetlin

export TMInput, TMClassifier, train!, train_and_monitor!, predict, accuracy, save, load

using Dates
using Random
using Base.Threads
using Serialization
using Printf: @printf


Base.exit_on_sigint(false)

unzip(a) = (getfield.(a, x) for x in fieldnames(eltype(a)))


abstract type AbstractTMInput <: AbstractVector{Bool} end

# Mutable struct is up to 10% faster
mutable struct TMInput <: AbstractTMInput
    const chunks::Memory{UInt64}
    const len::Int64

    function TMInput(x::AbstractArray{Bool})
        len = length(x)
        chunks::Memory{UInt64} = Memory{UInt64}(undef, ceil(Int, len / 64))
        @inbounds for i in eachindex(chunks)
            chunk::UInt64 = zero(UInt64)
            @inbounds @simd for ii in 0:63
                n = i * 64 - 63 + ii
                chunk |= x[n] << ii
            end
            chunks[i] = chunk
        end
        return new(chunks, len)
    end
    
    function TMInput(x::AbstractArray{UInt64}, len::Int64)
        return new(copy(x), len)
    end
end

Base.IndexStyle(::Type{<:TMInput}) = IndexLinear()
Base.size(x::TMInput)::Tuple{Int64} = (x.len,)
Base.getindex(x::TMInput, i::Int)::Bool = x.chunks[i]
Base.sum(x::TMInput)::Int = sum(count_ones, x.chunks)
@inline function Base.getindex(x::TMInput, i::Int)::Bool
    @boundscheck checkbounds(x, i)
    chunk_idx = (i - 1) >>> 6 + 1
    bit_idx = (i - 1) & 63
    @inbounds return (x.chunks[chunk_idx] >> bit_idx) & 1 == 1
end


booleanize(x, ts...) = TMInput(vec(vec(x) .> reshape([ts...], 1, :)))


mutable struct TATeam{StateType}
    positive_clauses::Union{Matrix{StateType}, Nothing}
    negative_clauses::Union{Matrix{StateType}, Nothing}
    positive_clauses_inverted::Union{Matrix{StateType}, Nothing}
    negative_clauses_inverted::Union{Matrix{StateType}, Nothing}
    # Helper masks for fast evaluation
    const positive_included_literals::Matrix{UInt64}
    const negative_included_literals::Matrix{UInt64}
    const positive_included_literals_inverted::Matrix{UInt64}
    const negative_included_literals_inverted::Matrix{UInt64}

    const clause_size::Int64
    const include_limit::StateType
    const state_min::StateType
    const state_max::StateType

    function TATeam{StateType}(clause_size::Int64, ta_clauses_num::Int64, include_limit::Int64, state_min::Int64, state_max::Int64) where StateType
        chunks_size = ceil(Int, clause_size / 64)
        # Initialize clauses to include_limit - 1 (exclude but close to include) or just include_limit (include)
        # Standard TM init is often random or center. Here we follow CoTM: action_threshold - 1
        positive_clauses = fill(StateType(include_limit - 1), chunks_size * 64, ta_clauses_num)
        negative_clauses = fill(StateType(include_limit - 1), chunks_size * 64, ta_clauses_num)
        positive_clauses_inverted = fill(StateType(include_limit - 1), chunks_size * 64, ta_clauses_num)
        negative_clauses_inverted = fill(StateType(include_limit - 1), chunks_size * 64, ta_clauses_num)

        positive_included_literals = fill(zero(UInt64), chunks_size, ta_clauses_num)
        negative_included_literals = fill(zero(UInt64), chunks_size, ta_clauses_num)
        positive_included_literals_inverted = fill(zero(UInt64), chunks_size, ta_clauses_num)
        negative_included_literals_inverted = fill(zero(UInt64), chunks_size, ta_clauses_num)

        return new{StateType}(positive_clauses, negative_clauses, positive_clauses_inverted, negative_clauses_inverted, positive_included_literals, negative_included_literals, positive_included_literals_inverted, negative_included_literals_inverted, clause_size, include_limit, state_min, state_max)
    end
end


mutable struct TMClassifier{ClassType, N, I, TMType}
    classes_num::Int64
    clauses_num::Int64
    T::Int64
    S::Int64
    s::Int64
    L::Int64
    LF::Int64
    const include_limit::Int64
    const state_min::Int64
    const state_max::Int64
    const clauses::TMType

    function TMClassifier(x::TMInput, Y::Vector, clauses_num::Int64, T::Int64, S::Int64; states_num::Int64=256, include_limit::Int64=128, L::Int64=16, LF::Int64=4)
        ClassType = typeof(first(Y))
        N = length(x.chunks)
        I = ceil(Int, N / 64)
        s = round(Int, length(x) / S)
        state_max = states_num - 1
        StateType = ifelse(state_max <= typemax(UInt8), UInt8, UInt16)
        if ClassType == Bool
            TMType = TATeam{StateType}
            clauses = TATeam{StateType}(length(x), clauses_num, include_limit, 0, state_max)
            classes_num = 2
        else
            ta_clauses_num = floor(Int, clauses_num / 2)
            TMType = Dict{ClassType, TATeam{StateType}}
            clauses::TMType = Dict()
            for cls in unique(Y)
                clauses[cls] = TATeam{StateType}(length(x), ta_clauses_num, include_limit, 0, state_max)
            end
            classes_num = length(unique(Y))
        end
        return new{ClassType, N, I, TMType}(classes_num, clauses_num, T, S, s, L, LF, include_limit, 0, states_num - 1, clauses)
    end
end

# Evaluate0: Calculate errors.
# Returns (errors, included_literals_count)
@inline function evaluate_clause(tm::TMClassifier{<:Any, N}, x::TMInput, literals::SubArray{UInt64}, literals_inverted::SubArray{UInt64})::Tuple{Int, Int} where N
    errors::Int = 0
    included::Int = 0
    @inbounds for i in 1:N
        # Literal is active (included) if bit is set in literals/literals_inverted mask
        # Error if (Active AND InputMismatch)
        # InputMismatch for normal literal: x bit is 0
        # InputMismatch for inverted literal: x bit is 1

        # lit_mask: 1 where literal is included.
        # x.chunks: 1 where input is true.

        # Error condition for normal literal: included (1) AND input (0) -> (lit & ~x)
        # Error condition for inverted literal: included (1) AND input (1) -> (lit_inv & x)

        l = literals[i]
        li = literals_inverted[i]

        val = (l & ~x.chunks[i]) | (li & x.chunks[i])
        errors += count_ones(val)
        included += count_ones(l) + count_ones(li)
    end
    return errors, included
end

# "Hard" Vote (Vote0): returns 1 if errors <= LF, else 0
function vote(tm::TMClassifier, ta::TATeam, x::TMInput)::Tuple{Int64, Int64}
    pos::Int64 = 0
    neg::Int64 = 0

    # We iterate over clauses.
    # ta.positive_included_literals is Matrix{UInt64} (chunks x clauses)

    num_clauses = size(ta.positive_included_literals, 2)

    @inbounds for i in 1:num_clauses
        # Check positive clauses (Weight +1 if active)
        err_p, _ = evaluate_clause(tm, x, @view(ta.positive_included_literals[:, i]), @view(ta.positive_included_literals_inverted[:, i]))
        if err_p <= tm.LF
            pos += 1
        end

        # Check negative clauses (Weight -1 if active)
        err_n, _ = evaluate_clause(tm, x, @view(ta.negative_included_literals[:, i]), @view(ta.negative_included_literals_inverted[:, i]))
        if err_n <= tm.LF
            neg += 1
        end
    end
    return pos, neg
end

# Helper to sync the bitmasks (literals/inverted) with the state arrays (c/ci) after updates
@inline function sync_masks!(tm::TMClassifier{<:Any, N}, ta::TATeam{StateType}, clause_idx::Int,
                             c::SubArray{StateType}, ci::SubArray{StateType},
                             literals::SubArray{UInt64}, literals_inverted::SubArray{UInt64}) where {N, StateType}
    limit = ta.include_limit
    last_N = 63 - ((N << 6) - ta.clause_size)

    @inbounds for i in 1:N
        a, b = zero(UInt64), zero(UInt64)
        base = (i - 1) << 6
        stop_bit = (i == N) ? last_N : 63

        # Vectorize? The loop is small (64 iterations), compiler often handles this well.
        @simd for ii in 0:stop_bit
            bit = one(UInt64) << ii
            # Update masks based on state
            if c[base + ii + 1] >= limit
                a |= bit
            end
            if ci[base + ii + 1] >= limit
                b |= bit
            end
        end
        literals[i] = a
        literals_inverted[i] = b
    end
end

# Deterministic Fit (Fit0)
# need > 0: Target Class (Strengthen)
# need < 0: Incorrect Predicted Class (Weaken)
function fit0!(tm::TMClassifier{<:Any, N}, ta::TATeam{StateType}, x::TMInput, need::Int) where {N, StateType}
    num_clauses = size(ta.positive_included_literals, 2)

    # Process Positive Polarity Clauses
    @inbounds for j in 1:num_clauses
        c = view(ta.positive_clauses, :, j)
        ci = view(ta.positive_clauses_inverted, :, j)
        l = view(ta.positive_included_literals, :, j)
        li = view(ta.positive_included_literals_inverted, :, j)

        errors, included = evaluate_clause(tm, x, l, li)
        term_active = errors <= tm.LF
        can_grow = included <= tm.L

        # CoTM Logic for Positive Polarity Clause (Weight +1)
        # If need > 0 (Target):
        #   Reinforce if Term Active AND Literal Match AND Can Grow
        #   Decay if NOT (Term Active AND Literal Match)
        # If need < 0 (Predicted):
        #   Weaken if Term Active AND Literal Mismatch (exclusion)

        if need > 0
            # Target Class Update
            @inbounds @simd for i in 1:N
                pos_input = x.chunks[i]
                neg_input = ~x.chunks[i]
                base = i * 64 - 63

                # Bits
                # Literal Match (Normal): included & input
                # Literal Match (Inverted): included & !input

                # We iterate bits.

                # Logic per feature k:
                # literal = (is_negated ? !input : input)
                # match = literal (since we want the literal to evaluate to true)
                #
                # if term_active and match and can_grow: state += 1
                # else: state -= 1

                # Optimization: Iterate all bits
                # Since we update almost all states (either + or -), we loop 0:63

                current_l = l[i]
                current_li = li[i]

                # Iterate 64 bits
                w_pos = pos_input
                w_neg = neg_input

                for ii in 0:63
                     idx = base + ii
                     bit = one(UInt64) << ii
                     input_bit = (w_pos & bit) != 0

                     # Normal Literal (Non-Negated)
                     # match = input_bit
                     if term_active && input_bit && can_grow
                         if c[idx] < ta.state_max; c[idx] += one(StateType); end
                     else
                         if c[idx] > ta.state_min; c[idx] -= one(StateType); end
                     end

                     # Inverted Literal (Negated)
                     # match = !input_bit
                     if term_active && !input_bit && can_grow
                         if ci[idx] < ta.state_max; ci[idx] += one(StateType); end
                     else
                         if ci[idx] > ta.state_min; ci[idx] -= one(StateType); end
                     end
                end
            end
        elseif need < 0
            # Predicted Class Update (Weaken)
            # if need < 0 and term and !literal and excluded
            #   automaton += 1
            if term_active
                 @inbounds @simd for i in 1:N
                    pos_input = x.chunks[i]
                    base = i * 64 - 63

                    for ii in 0:63
                        idx = base + ii
                        input_bit = (pos_input >> ii) & 1 == 1

                        # Normal Literal
                        # !literal => !input_bit
                        # excluded => c[idx] < limit
                        if !input_bit && c[idx] < ta.include_limit
                            if c[idx] < ta.state_max; c[idx] += one(StateType); end
                        end

                        # Inverted Literal
                        # !literal => !(!input_bit) => input_bit
                        # excluded => ci[idx] < limit
                        if input_bit && ci[idx] < ta.include_limit
                            if ci[idx] < ta.state_max; ci[idx] += one(StateType); end
                        end
                    end
                end
            end
        end
        # Sync masks after update
        sync_masks!(tm, ta, j, c, ci, l, li)
    end

    # Process Negative Polarity Clauses (Weight -1)
    # Logic is inverted relative to positive clauses?
    # In CoTM Zig, clauses have weights.
    # Here, 'Negative Clauses' act as voting -1.
    # If need > 0 (Target), we want vote to be higher. Negative clauses reduce vote.
    # So we want to WEAKEN Negative Clauses if they are active.
    # If need < 0 (Predicted), we want vote to be lower. Negative clauses reduce vote.
    # So we want to STRENGTHEN Negative Clauses.

    # Mapping CoTM "weights" logic to 2-team logic:
    # Target (need > 0): Treat 'Negative Clauses' like Predicted update (Weaken).
    # Predicted (need < 0): Treat 'Negative Clauses' like Target update (Strengthen).

    @inbounds for j in 1:num_clauses
        c = view(ta.negative_clauses, :, j)
        ci = view(ta.negative_clauses_inverted, :, j)
        l = view(ta.negative_included_literals, :, j)
        li = view(ta.negative_included_literals_inverted, :, j)

        errors, included = evaluate_clause(tm, x, l, li)
        term_active = errors <= tm.LF
        can_grow = included <= tm.L

        # Invert 'need' logic for negative team
        if need > 0 # Target: We want total vote UP. Neg clauses pull DOWN. So SUPPRESS them.
             if term_active
                 @inbounds @simd for i in 1:N
                    pos_input = x.chunks[i]
                    base = i * 64 - 63
                    for ii in 0:63
                        idx = base + ii
                        input_bit = (pos_input >> ii) & 1 == 1
                        if !input_bit && c[idx] < ta.include_limit
                            if c[idx] < ta.state_max; c[idx] += one(StateType); end
                        end
                        if input_bit && ci[idx] < ta.include_limit
                            if ci[idx] < ta.state_max; ci[idx] += one(StateType); end
                        end
                    end
                end
            end
        elseif need < 0 # Predicted: We want total vote DOWN. Neg clauses pull DOWN. So REINFORCE them.
            @inbounds @simd for i in 1:N
                pos_input = x.chunks[i]
                base = i * 64 - 63
                for ii in 0:63
                     idx = base + ii
                     input_bit = (pos_input >> ii) & 1 == 1

                     if term_active && input_bit && can_grow
                         if c[idx] < ta.state_max; c[idx] += one(StateType); end
                     else
                         if c[idx] > ta.state_min; c[idx] -= one(StateType); end
                     end

                     if term_active && !input_bit && can_grow
                         if ci[idx] < ta.state_max; ci[idx] += one(StateType); end
                     else
                         if ci[idx] > ta.state_min; ci[idx] -= one(StateType); end
                     end
                end
            end
        end
        sync_masks!(tm, ta, j, c, ci, l, li)
    end
end


function train_and_monitor!(tm::TMClassifier{ClassType}, x_train::Vector{TMInput}, y_train::Vector{ClassType}, x_test::Vector{TMInput}, y_test::Vector{ClassType}, epochs::Int64; test_every::Int64=10000, index::Bool=false) where ClassType
    @printf("Time(s) | Epoch | Progress | Train Acc. | Test Acc.  | Best Acc.  | Fit Rate   | Test Rate\n")

    len = length(y_train)
    total_samples = len * epochs
    trained_count = 0
    best_acc = 0.0
    start_time = time()

    correct = Atomic{Int}(0)

    for epoch in 1:epochs
        p = randperm(len)
        for i in 1:test_every:len
            limit = min(i + test_every - 1, len)
            batch_idxs = view(p, i:limit)
            batch_size = length(batch_idxs)

            t_start = time()
            atomic_xchg!(correct, 0)
            @threads for idx in batch_idxs
                x, y = x_train[idx], y_train[idx]
                if predict(tm, x) == y
                    atomic_add!(correct, 1)
                end
                train!(tm, x, y)
            end
            t_fit = time() - t_start

            trained_count += batch_size
            train_acc = correct[] / batch_size * 100

            t_start = time()
            acc = accuracy(predict(tm, x_test), y_test) * 100
            t_test = time() - t_start

            best_acc = max(best_acc, acc)

            @printf("%7.1f | %5.3f | %7.1f%% | %10.1f | %10.1f | %10.1f | %10.0f | %10.0f\n",
                time() - start_time, trained_count / len, trained_count / total_samples * 100,
                train_acc, acc, best_acc, batch_size / t_fit, length(y_test) / t_test)
        end
    end
end


function predict(tm::TMClassifier{ClassType}, x::TMInput; index::Bool=false)::ClassType where ClassType <: Bool
    pos, neg = vote(tm, tm.clauses, x)
    # Binary: vote = pos - neg. if > 0, true.
    return (pos - neg) > 0
end


function predict(tm::TMClassifier{ClassType}, x::TMInput; index::Bool=false)::ClassType where ClassType
    best_vote::Int64 = typemin(Int64)
    best_cls::ClassType = first(keys(tm.clauses))

    @inbounds for (cls, ta) in tm.clauses
        p, n = vote(tm, ta, x)
        v = p - n
        if v > best_vote
            best_vote = v
            best_cls = cls
        end
    end
    return best_cls
end


function predict(tm::TMClassifier{ClassType}, X::Vector{TMInput}; index::Bool=true)::Vector{ClassType} where ClassType
    predicted::Vector{ClassType} = Vector{ClassType}(undef, length(X))
    @threads for i in eachindex(X)
        predicted[i] = predict(tm, X[i], index=index)
    end
    return predicted
end


function accuracy(predicted::Vector{T}, Y::Vector{T})::Float64 where T
    @assert length(predicted) === length(Y)
    return sum(@inbounds p === y for (p, y) in zip(predicted, Y); init=0) / length(Y)
end

# Fit0 Logic: Predict first, then deterministic update
function train!(tm::TMClassifier{ClassType}, x::TMInput, y::ClassType; index::Bool=false) where ClassType <: Bool
    # Binary case
    # Predict
    pred = predict(tm, x)

    if pred != y
        # Target is y.
        # If y is true (1), need > 0.
        # If y is false (0), target is negative team?
        # In binary TM: One team.
        # If y=true: need +1. If y=false: need -1.

        need = (y == true) ? 1 : -1
        fit0!(tm, tm.clauses, x, need)
    end
end


function train!(tm::TMClassifier{ClassType}, x::TMInput, y::ClassType; index::Bool=false) where ClassType
    # Multiclass case

    # 1. Predict
    best_vote::Int64 = typemin(Int64)
    pred_cls::ClassType = y # Default

    # To implement exactly fit0, we need the predicted class.
    # Note: Optimization - we can skip voting for y if we only care if y is max,
    # but to get 'pred_cls', we need to scan all.

    # Simple search
    @inbounds for (cls, ta) in tm.clauses
        p, n = vote(tm, ta, x)
        v = p - n
        if v > best_vote
            best_vote = v
            pred_cls = cls
        end
    end

    # 2. Update
    if pred_cls != y
        # Strengthen Target
        fit0!(tm, tm.clauses[y], x, 1)
        # Weaken Predicted
        fit0!(tm, tm.clauses[pred_cls], x, -1)
    end
end


function train!(tm::TMClassifier{ClassType}, X::Vector{TMInput}, Y::Vector{ClassType}; shuffle::Bool=true, index::Bool=false) where ClassType
    @threads for i in ifelse(shuffle, randperm(length(Y)), eachindex(Y))
        train!(tm, X[i], Y[i], index=index)
    end
end


function train!(tm::TMClassifier{ClassType}, x_train::Vector{TMInput}, y_train::Vector{ClassType}, x_test::Vector{TMInput}, y_test::Vector{ClassType}, epochs::Int64; shuffle::Bool=true, index::Bool=false, verbose::Int=1, best_tms_size::Int64=0, best_tms_compile::Bool=true)::Vector{Tuple{TMClassifier, Float64}} where ClassType
    @assert best_tms_size in 0:2000
    if verbose > 0
        density = round(sum(sum(x) for x in x_train) / (length(x_train[1]) * length(x_train)) * 100, digits=2)
        println("\nClasses: $(tm.classes_num), clauses: $(tm.clauses_num), T: $(tm.T), S: $(tm.S) (s: $(tm.s)), L: $(tm.L), LF: $(tm.LF), states_num: $(tm.state_max + 1), include_limit: $(tm.include_limit).")
        println("Input vector size: $(length(x_train[1])) bits, density: $(density)%, training dataset size: $(length(y_train)), testing dataset size: $(length(y_test)).")
        println("Using Deterministic Fit (CoTM fit0/evaluate0).")
        println("Running in $(nthreads()) threads. Accuracy over $(epochs) epochs:\n")
    end
    best_acc::Float64 = 0.0
    best_tms = Tuple{TMClassifier, Float64}[]
    all_time = @elapsed begin
        @inbounds for i in 1:epochs
            training_time = @elapsed train!(tm, x_train, y_train, shuffle=shuffle, index=index)
            testing_time = @elapsed predicted = predict(tm, x_test, index=index)
            acc = accuracy(predicted, y_test)
            best_acc = ifelse(acc > best_acc, acc, best_acc)
            if best_tms_size > 0
                push!(best_tms, (best_tms_compile ? compile(tm) : deepcopy(tm), acc))
                sort!(best_tms, by=last, rev=true)
                best_tms = best_tms[1:clamp(length(best_tms), length(best_tms), best_tms_size)]
            end
            if verbose > 0
                @printf("#%s  Accuracy: %.2f%%  Best: %.2f%%  Training: %.3fs  Testing: %.3fs\n", i, acc * 100, best_acc * 100, training_time, testing_time)
            end
        end
    end
    if verbose > 0
        elapsed = Time(0) + Second(floor(Int, all_time))
        multiplier = ifelse(ClassType == Bool, 1, 2)
        average_clause_density = round((literals_sum(tm) / (tm.classes_num * tm.clauses_num * multiplier)) / length(x_train[1]) * 100, digits=2)
        @printf("\n%s epochs done in %s. Best accuracy: %.2f%%.\n", epochs, elapsed, best_acc * 100)
        println("Average clause literal density: $(average_clause_density)%. Using literals index: $(index).\n")
    end
    return best_tms
end


@inline compile!(ta::TATeam) = nothing # ta.positive_clauses = ta.negative_clauses = ta.positive_clauses_inverted = ta.negative_clauses_inverted = nothing

function compile(tm::TMClassifier{<:Bool})
    tmc = deepcopy(tm)
    compile!(tmc.clauses)
    return tmc
end

function compile(tm::TMClassifier)
    tmc = deepcopy(tm)
    foreach(compile!, values(tmc.clauses))
    return tmc
end


function save(tm::Union{TMClassifier, Tuple{TMClassifier, Float64}, Vector{Tuple{TMClassifier, Float64}}}, filepath::AbstractString)
    if !endswith(filepath, ".tm")
        filepath = string(filepath, ".tm")
    end
    print("Saving model to $(filepath)... ")
    Serialization.serialize(filepath, tm)
    println("Done.\n")
end


function load(filepath::AbstractString)
    if !endswith(filepath, ".tm")
        filepath = string(filepath, ".tm")
    end
    print("Loading model from $(filepath)... ")
    println("Done.\n")
    return Serialization.deserialize(filepath)
end


function benchmark(tm::TMClassifier{ClassType}, X::Vector{TMInput}, Y::Vector{ClassType}, loops::Int64; warmup::Bool=true, index::Bool=false) where ClassType
    density = round(sum(sum(x) for x in X) / (length(X[1]) * length(X)) * 100, digits=2)
    multiplier = ifelse(ClassType == Bool, 1, 2)
    average_clause_density = round((literals_sum(tm) / (tm.classes_num * tm.clauses_num * multiplier)) / length(X[1]) * 100, digits=2)
    @printf("CPU: %s\n", Sys.cpu_info()[1].model)
    @printf("Running in %s threads.\n", nthreads())
    println("Input vector size: $(length(X[1])) bits. Density: $(density)%")
    println("Average clause literal density: $(average_clause_density)%. Using literals index: $(index).")
    print("Preparing input data for benchmark... ")
    GC.gc()
    prepare_time = @elapsed begin
        # Permutate in random order
        len = length(Y)
        perm = Vector{Int32}(undef, len * loops)
        i::Int64 = 0
        @inbounds @fastmath for _ in 1:loops
            @inbounds @fastmath for r in Random.shuffle(UnitRange{Int32}(1:len))
                i += 1
                perm[i] = r
            end
        end
        # Multiply X and Y by loops times
        _X::Vector{TMInput} = Vector{TMInput}(undef, length(perm))
        @threads for i in eachindex(_X)
            # This is 3.5x faster than deepcopy()
            _X[i] = TMInput(X[perm[i]].chunks, X[perm[i]].len)
            # _X[i] = deepcopy(X[perm[i]])
        end
        X = _X
        Y = Y[perm]
    end
    @printf("Done. Elapsed %.3f seconds.\n", prepare_time)
    GC.gc()
    X_size = Base.summarysize(X[1]) * length(X)
    if warmup
        print("Warm-up started... ")
        warmup_time = @elapsed begin
            predict(tm, X, index=index)
        end
        @printf("Done. Elapsed %.3f seconds.\n", warmup_time)
    end
    print("Benchmark for TMClassifier model started... ")
    GC.gc()
    GC.enable(false)
    bench_time = @elapsed begin
        predicted = predict(tm, X, index=index)
    end
    println("Done.")
    GC.enable(true)
    @printf("%s predictions processed in %.3f seconds.\n", length(predicted), bench_time)
    @printf("Performance: %s predictions per second.\n", floor(Int, length(predicted) / bench_time))
    @printf("Throughput: %.3f GB/s.\n", X_size / 1024^3 / bench_time)
    @printf("Input data size: %.3f GB.\n", X_size / 1024^3)
    multiplier = (ClassType == Bool) ? 2 : length(keys(tm.clauses))
    @printf("Parameters during training: %s.\n", tm.clauses_num * multiplier * length(X[1]) * 2)
    @printf("Parameters after training and compilation: %s.\n", literals_sum(tm))
    @printf("Accuracy: %.2f%%.\n\n", accuracy(predicted, Y) * 100)
end


function literals_count(ta::TATeam)
    return (
        sum(count_ones, ta.positive_included_literals),
        sum(count_ones, ta.negative_included_literals),
        sum(count_ones, ta.positive_included_literals_inverted),
        sum(count_ones, ta.negative_included_literals_inverted)
    )
end

literals_sum(tm::TMClassifier{<:Bool}) = sum(literals_count(tm.clauses))
literals_sum(tm::TMClassifier) = sum(sum(literals_count(c)) for (_, c) in tm.clauses)

end # module
