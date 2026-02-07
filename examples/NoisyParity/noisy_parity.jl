include("../../src/Tsetlin.jl")
using .Tsetlin: TMInput, TMClassifier, train!, predict, accuracy

function generate_noisy_parity(n_examples=10000, n_features=12, n_vars=4, noise=0.1)
    X = rand(Bool, n_examples, n_features)
    Y = Vector{Int8}(undef, n_examples)
    for i in 1:n_examples
        # Четность первых n_vars бит
        parity = sum(X[i, 1:n_vars]) % 2
        # Добавляем шум
        if rand() < noise
            Y[i] = 1 - parity
        else
            Y[i] = parity
        end
    end
    # Конвертация в TMInput
    x_tm = [TMInput(X[i, :]) for i in 1:n_examples]
    return x_tm, Y
end

# 1. Данные
x_train, y_train = generate_noisy_parity(20000, 12, 4, 0.10) # Для теста возьмем без шума
x_test, y_test = generate_noisy_parity(5000, 12, 4, 0.0)

# 2. Модель (Параметры из оригинального HTM Demo)
# CLAUSES=16, T=1500, S=32.1
tm = TMClassifier(x_train[1], y_train, 16, 1000, 32.1, states_num=100)

# 3. Обучение
println("Starting training on Noisy Parity...")
train!(tm, x_train, y_train, x_test, y_test, 50)