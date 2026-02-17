include("../../src/Tsetlin.jl")
using .Tsetlin
using MLDatasets: MNIST
using Random

# Data
x_train, y_train = MNIST(:train)[:]
x_test, y_test = MNIST(:test)[:]

# Booleanize
x_train = [booleanize(x, 0.5) for x in eachslice(x_train, dims=3)]
x_test = [booleanize(x, 0.5) for x in eachslice(x_test, dims=3)]

# Convert y to Int8
y_train = Int8.(y_train)
y_test = Int8.(y_test)

# Parameters
CLAUSES = 8
T = 80
S = 5.0
L = 40

tm = TMClassifier(x_train[1], y_train, CLAUSES, T, S, L=L, states_num=100)

println("Training 10-class MNIST")
train!(tm, x_train, y_train, x_test, y_test, 1)
