include("../../src/Tsetlin.jl")

using Printf
using Random
using Base.Threads
import Pkg
[Base.find_package(p) === nothing && Pkg.add(p) for p in ["MLDatasets"]]

using MLDatasets: FashionMNIST
using .Tsetlin: TMInput, TMClassifier, train!, train_and_monitor!, predict, accuracy, save, load, unzip, booleanize, benchmark, compile

# --- ПАРАМЕТРЫ ШУМА ---
# 0.5 (50%) шума создает максимальную энтропию (худший случай для разреженных алгоритмов)
const NOISE_RATIO = 0.0

function apply_noise!(dataset::Vector{TMInput}, ratio::Float64)
    ratio <= 0 && return
    println("Injecting $(ratio * 100)% noise to kill sparsity...")
    # Генерируем шум параллельно
    @threads for i in eachindex(dataset)
        chunks = dataset[i].chunks
        r = Random.default_rng()
        for c in eachindex(chunks)
            mask = zero(UInt64)
            # Генерируем маску шума.
            # Для 0.5 можно было бы просто rand(UInt64), но сделаем честно для любого ratio.
            for b in 0:63
                if rand(r) < ratio
                    mask |= (one(UInt64) << b)
                end
            end
            # XOR переворачивает биты (0->1, 1->0), ломая структуру нулей
            chunks[c] ⊻= mask
        end
    end
end

println("Loading FashionMNIST...")
x_train, y_train = unzip([FashionMNIST(:train)...])
x_test, y_test = unzip([FashionMNIST(:test)...])

# 4-bit booleanization
println("Binarizing...")
x_train = [booleanize(x, 0, 0.25, 0.5, 0.75) for x in x_train]
x_test = [booleanize(x, 0, 0.25, 0.5, 0.75) for x in x_test]

# --- ДОБАВЛЯЕМ ШУМ ---
apply_noise!(x_train, NOISE_RATIO)
apply_noise!(x_test, NOISE_RATIO)

# Convert y_train and y_test to the Int8 type to save memory
y_train = Int8.(y_train)
y_test = Int8.(y_test)

CLAUSES = 200
T = 20
S = 200
L = 150
LF = 75

EPOCHS = 100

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

# Training the TM model
tm = TMClassifier(x_train[1], y_train, CLAUSES, T, S, L=L, LF=LF, states_num=256, include_limit=128)

println("\n--- Starting Benchmark with NOISE ---")
# Прогреваем JIT перед замером
train!(tm, x_train[1], y_train[1])

train_and_monitor!(tm, x_train, y_train, x_test, y_test, EPOCHS, test_every=100000, index=false)