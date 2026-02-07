# =============================================================================
# SETUP
# =============================================================================
include("../../src/Tsetlin.jl") # Ensure this path is correct for your setup

using Random
using Printf
using Statistics
using Logging
import Pkg; Pkg.add("TensorBoardLogger")
using TensorBoardLogger;

# Import Tsetlin components
using .Tsetlin: TMInput, TMClassifier, train!, predict

# =============================================================================
# 1. THE ENVIRONMENT
# =============================================================================
mutable struct DodgerEnv
    grid_h::Int
    grid_w::Int
    player_x::Int
    rocks::Vector{Tuple{Int, Int}}
    score::Int

    function DodgerEnv()
        return new(12, 7, 4, [], 0)
    end
end

function reset!(env::DodgerEnv)
    env.player_x = 4
    empty!(env.rocks)
    env.score = 0
    return env
end

function spawn_rock!(env::DodgerEnv)
    # Slightly harder spawn logic to prevent "easy" streaks
    if rand() < 0.45
        new_x = rand(1:env.grid_w)
        push!(env.rocks, (new_x, env.grid_h))
    end
end

function step!(env::DodgerEnv, action::Int)
    # Action: 1=Left, 2=Stay, 3=Right

    # 1. Move Player
    if action == 1 && env.player_x > 1
        env.player_x -= 1
    elseif action == 3 && env.player_x < env.grid_w
        env.player_x += 1
    end

    # 2. Check collisions (Moved into rock at Y=1)
    for (rx, ry) in env.rocks
        if rx == env.player_x && ry == 1
            return true
        end
    end

    # 3. Move Rocks Down
    next_rocks = Tuple{Int, Int}[]
    collision = false

    for (rx, ry) in env.rocks
        next_y = ry - 1
        if next_y == 1 && rx == env.player_x
            collision = true
        end
        if next_y > 0
            push!(next_rocks, (rx, next_y))
        end
    end

    env.rocks = next_rocks

    if !collision
        spawn_rock!(env)
        env.score += 1
    end

    return collision
end

# =============================================================================
# 2. SENSORY SYSTEM
# =============================================================================
function encode_state(env::DodgerEnv)
    bits = Bool[]
    offsets = -2:2 # Look 2 left, 2 right

    # Metadata for training decisions
    has_critical_danger = false
    has_any_danger = false

    # 1. CRITICAL DANGER (Row 1) - The "Kill Zone"
    for off in offsets
        target_x = env.player_x + off
        danger = false
        if target_x >= 1 && target_x <= env.grid_w
            for (rx, ry) in env.rocks
                if rx == target_x && ry == 1
                    danger = true;
                    has_critical_danger = true
                    has_any_danger = true
                    break
                end
            end
        end
        push!(bits, danger)
    end

    # 2. NEAR DANGER (Rows 2-3) - Urgent
    for off in offsets
        target_x = env.player_x + off
        danger = false
        if target_x >= 1 && target_x <= env.grid_w
            for (rx, ry) in env.rocks
                if rx == target_x && ry >= 2 && ry <= 3
                    danger = true;
                    has_any_danger = true
                    break
                end
            end
        end
        push!(bits, danger)
    end

    # 3. FAR DANGER (Rows 4-7) - Planning
    for off in offsets
        target_x = env.player_x + off
        danger = false
        if target_x >= 1 && target_x <= env.grid_w
            for (rx, ry) in env.rocks
                if rx == target_x && ry >= 4 && ry <= 7
                    danger = true; break
                end
            end
        end
        push!(bits, danger)
    end

    # 4. Wall Sensors
    push!(bits, env.player_x == 1)
    push!(bits, env.player_x == env.grid_w)

    # Pad to 64 bits
    len = length(bits)
    if len < 64
        append!(bits, falses(64 - len))
    end

    return TMInput(bits), has_critical_danger, has_any_danger
end

# =============================================================================
# 3. TRAINING LOOP WITH TENSORBOARD
# =============================================================================

function run_dodger()
    println("--- Tsetlin Machine Dodger (Optimized Training) ---")
    println("Logging to: tsetlin_logs/")

    # Initialize TensorBoard Logger
    # It creates a folder named 'tsetlin_logs' in the current directory
    # 'min_level=Logging.Info' ensures our @info tags are captured
    logger = TBLogger("tsetlin_logs/dodger_run", min_level=Logging.Info)

    env = DodgerEnv()
    dummy_input, _, _ = encode_state(env)

    # Tuned Hyperparameters
    CLAUSES = 60
    T = 60
    S = 100.0
    L = 20
    LF = 70

    tm = TMClassifier(dummy_input, [1, 2, 3], CLAUSES, T, round(Int, S), L=L, LF=LF, include_limit=60)

    EPISODES = 1500000

    # RL settings
    epsilon = 0.6
    min_epsilon = 0.02
    decay = 0.999

    scores = Int[]

    # We use 'with_logger' to ensure all @info calls inside this block go to TensorBoard
    with_logger(logger) do
        for episode in 1:EPISODES
            reset!(env)
            done = false

            while !done
                state_tm, is_critical, is_dangerous = encode_state(env)

                action = predict(tm, state_tm)

                # Explore
                if rand() < epsilon
                    action = rand([1, 2, 3])
                end

                last_state = state_tm

                # Step
                died = step!(env, action)

                if !died
                    # --- INTELLIGENT TRAINING ---
                    if is_critical
                        # Critical survival -> Train hard
                        for _ in 1:3
                            train!(tm, last_state, action)
                        end
                    elseif is_dangerous
                        # Standard danger -> Train normally
                        train!(tm, last_state, action)
                    else
                        # No danger -> Skip training (reduce noise)
                    end
                else
                    done = true
                end
            end

            epsilon = max(min_epsilon, epsilon * decay)
            push!(scores, env.score)

            # --- LOGGING ---
            if episode % 100 == 0
                avg = mean(scores[max(1, end-100):end])
                max_s = maximum(scores[max(1, end-100):end])

                # Print to Console
                @printf("Ep %4d | Avg: %6.1f | Max: %3d | Eps: %.2f\n",
                    episode, avg, max_s, epsilon)

                # Log to TensorBoard
                # These keys (avg_score, etc.) become charts in TensorBoard
                @info "metrics" avg_score=avg max_score=max_s epsilon=epsilon episode=episode
            end
        end
    end # End with_logger

    # -------------------------------------------------------------------------
    # Visual Demo
    # -------------------------------------------------------------------------
    println("\nRunning Demo... (Ctrl+C to stop)")
    sleep(1.5)
    reset!(env)
    done = false

    while !done
        print("\033[2J\033[H") # ANSI Clear

        println("=== TSETLIN MASTER ===")
        println("Score: $(env.score)")
        println("+" * "-"^env.grid_w * "+")
        for y in env.grid_h:-1:1
            row = ""
            for x in 1:env.grid_w
                char = " "
                if y == 1 && x == env.player_x
                    char = "A"
                end
                for (rx, ry) in env.rocks
                    if rx == x && ry == y
                        char = (char == "A") ? "X" : "O"
                    end
                end
                row *= char
            end
            println("|" * row * "|")
        end
        println("+" * "-"^env.grid_w * "+")

        state_tm, _, _ = encode_state(env)
        action = predict(tm, state_tm)
        done = step!(env, action)

        sleep(0.06)
    end
    println("\nFinal Score: $(env.score)")
end

run_dodger()