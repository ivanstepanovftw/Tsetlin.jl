include("Tsetlin.jl")

using Printf
using Random
using Base.Threads
using InteractiveUtils # Required for code_native/code_llvm reflection
import Pkg
[Base.find_package(p) === nothing && Pkg.add(p) for p in ["MLDatasets"]]

using MLDatasets: MNIST
using .Tsetlin: TMInput, TMClassifier, train!, train_and_monitor!, predict, accuracy, save, load, unzip, booleanize, benchmark, compile
# Explicitly use the module to access internal symbols via reflection
using .Tsetlin

# --- NOISE PARAMETERS ---
const NOISE_RATIO = 0.0

function apply_noise!(dataset::Vector{TMInput}, ratio::Float64)
    ratio <= 0 && return
    println("Injecting $(ratio * 100)% noise to kill sparsity...")
    @threads for i in eachindex(dataset)
        chunks = dataset[i].chunks
        r = Random.default_rng()
        for c in eachindex(chunks)
            mask = zero(UInt64)
            for b in 0:63
                if rand(r) < ratio
                    mask |= (one(UInt64) << b)
                end
            end
            chunks[c] ⊻= mask
        end
    end
end

println("Loading MNIST...")
x_train, y_train = unzip([MNIST(:train)...])
x_test, y_test = unzip([MNIST(:test)...])

# 4-bit booleanization
println("Binarizing...")
x_train = [booleanize(x, 0, 0.25, 0.5, 0.75) for x in x_train]
x_test = [booleanize(x, 0, 0.25, 0.5, 0.75) for x in x_test]

apply_noise!(x_train, NOISE_RATIO)
apply_noise!(x_test, NOISE_RATIO)

y_train = Int8.(y_train)
y_test = Int8.(y_test)

CLAUSES = 20
T = 20
S = 200
L = 150
LF = 75

EPOCHS = 50

n_features = length(x_train[1])
n_chunks = length(x_train[1].chunks)
n_features_in_chunk = 64
n_classes = length(unique(y_train))
n_terms = CLAUSES * n_classes
ta_clauses = floor(Int, CLAUSES / 2)
chunks_bits_size = ceil(Int, n_features / 64) * 64
automata_bytes = n_classes * 4 * chunks_bits_size * ta_clauses
compiled_bytes = n_classes * 4 * n_chunks * ta_clauses * 8
println("Config: n_features_in_chunk = $(n_features_in_chunk), n_chunks = $(n_chunks), n_terms = $(n_terms)")
@printf("Model Size: Automata = %.2f MB, Weights = 0.00 MB, Compiled = %.2f MB\n", automata_bytes / 1024^2, compiled_bytes / 1024^2)

tm = TMClassifier(x_train[1], y_train, CLAUSES, T, S, L=L, LF=LF, states_num=256, include_limit=128)

println("\n--- Starting Benchmark with NOISE ---")

# 1. Warm-up
train!(tm, x_train[1], y_train[1])

# 2. Run 1 Epoch to let JIT optimize
println("Running 1st Epoch to optimize JIT...")
train_and_monitor!(tm, x_train, y_train, x_test, y_test, 1, test_every=10000, index=false)

# 3. Dump Disassembly and LLVM IR of the INTERNAL implementation
println("\n--- DUMPING JIT ARTIFACTS ---")
sample_input = x_test[1]

# Define the arguments for the internal keyword implementation call:
# (index_val, func_self, args...) -> (Bool, typeof(predict), TMClassifier, TMInput)
const KEYWORD_VAL = false # index=false
const ARG_TYPES = (Bool, typeof(Tsetlin.predict), typeof(tm), typeof(sample_input))

# Reflection: Find the internal implementation function (#predict#...) that matches our types.
predict_impl = nothing
predict_impl_sym = nothing

for s in names(Tsetlin; all=true)
    str_s = string(s)
    # Internal keyword implementations typically follow this pattern
    if occursin(r"^#predict#\d+$", str_s)
        f = getfield(Tsetlin, s)
        try
            # Check if this specific internal function accepts our concrete types
            if applicable(f, KEYWORD_VAL, Tsetlin.predict, tm, sample_input)
                global predict_impl = f
                global predict_impl_sym = s
                break
            end
        catch
            # ignore incompatible methods
        end
    end
end

if predict_impl !== nothing
    println("Found internal implementation: $predict_impl_sym")

    llvm_path = "predict_dump.ll"
    asm_path = "predict_dump.asm"

    open(llvm_path, "w") do f
        redirect_stdout(f) do
            println("; LLVM IR for internal $predict_impl_sym (bypassing wrapper)")
            # Use functional API to avoid macro context issues with variables
            InteractiveUtils.code_llvm(predict_impl, ARG_TYPES; debuginfo=:none)
        end
    end

    open(asm_path, "w") do f
        redirect_stdout(f) do
            println("; Native Assembly (Intel) for internal $predict_impl_sym (bypassing wrapper)")
            InteractiveUtils.code_native(predict_impl, ARG_TYPES; syntax=:intel, debuginfo=:none)
        end
    end

    println("Dumped LLVM IR to: $llvm_path")
    println("Dumped Assembly to: $asm_path")
else
    println("ERROR: Could not find applicable internal #predict# implementation.")
    # Fallback: try dumping the public wrapper, hoping user can follow the jump manually if needed
    println("Dumping public wrapper instead...")
    open("predict_wrapper.asm", "w") do f
        redirect_stdout(f) do
            @code_native syntax=:intel debuginfo=:none predict(tm, sample_input, index=false)
        end
    end
end
