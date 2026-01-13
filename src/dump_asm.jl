# dump_asm.jl
include("Tsetlin.jl")
using .Tsetlin
using InteractiveUtils # Нужен для @code_native

# 1. Подготовка данных для JIT-компиляции
# Создаем фиктивные данные, чтобы Julia скомпилировала функции под конкретные типы
println("Initializing model...")
input_size = 64 * 4 # 256 бит, 4 чанка UInt64 (подходит под AVX2)
x_raw = rand(Bool, input_size)
X = TMInput(x_raw)
y = [true, false]

# Создаем классификатор (10 клоузов, T=10, S=10.0)
tm = TMClassifier(X, y, 10, 10, 100)

# "Прогреваем" функции (выполняем один раз, чтобы JIT скомпилировал их)
train!(tm, X, true)
predict(tm, X)

# 2. Вытаскиваем внутренности для check_clause
# Нам нужно передать аргументы точно так же, как они передаются внутри функции vote(),
# то есть как SubArray (view), иначе Julia сгенерирует код для другого типа данных.
ta = tm.clauses
# Эмулируем: @view(ta.positive_included_literals[:, i])
lits = view(ta.positive_included_literals, :, 1)
lits_inv = view(ta.positive_included_literals_inverted, :, 1)
sum_clamp = ta.positive_included_literals_sum_clamp[1]

# 3. Вывод дизассемблера в файл
output_file = "tsetlin_disasm.asm"
println("Dumping assembly to $output_file ...")

open(output_file, "w") do io
    redirect_stdout(io) do
        println(";" ^ 60)
        println("; FUNCTION: check_clause (Inference Hot Path)")
        println("; Это цикл, который делает 32 млн предсказаний/сек")
        println(";" ^ 60)
        # debuginfo=:none убирает мусор с номерами строк
        # syntax=:intel делает код читаемым (dest, src)
        @code_native debuginfo=:none syntax=:intel Tsetlin.check_clause(tm, X, lits, lits_inv, sum_clamp)

        println("\n\n")
        println(";" ^ 60)
        println("; FUNCTION: aux_update (Training Hot Path)")
        println("; Битовая магия обновления весов")
        println(";" ^ 60)

        # Подготовка аргументов для aux_update (внутренняя функция feedback!)
        c = view(ta.positive_clauses, :, 1)
        ci = view(ta.positive_clauses_inverted, :, 1)
        l_idx = view(ta.positive_included_literals_idx, :, 1)

        @code_native debuginfo=:none syntax=:intel Tsetlin.aux_update(tm, ta, 1, c, ci, lits, lits_inv, ta.positive_included_literals_sum, ta.positive_included_literals_sum_clamp, l_idx)
    end
end

println("Done! Check $output_file")