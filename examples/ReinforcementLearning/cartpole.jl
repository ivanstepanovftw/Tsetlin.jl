include("../../src/Tsetlin.jl")

using Random
using Printf
using Statistics
using .Tsetlin: TMInput, TMClassifier, train!, predict, booleanize

# -----------------------------------------------------------------------------
# 1. Self-Contained CartPole Environment
# -----------------------------------------------------------------------------
mutable struct CartPoleEnv
    x::Float64
    x_dot::Float64
    theta::Float64
    theta_dot::Float64

    # Constants
    const gravity::Float64
    const total_mass::Float64
    const length::Float64
    const polemass_length::Float64
    const force_mag::Float64
    const tau::Float64
    const theta_threshold_radians::Float64
    const x_threshold::Float64

    function CartPoleEnv()
        masscart = 1.0
        masspole = 0.1
        total_mass = masscart + masspole
        l = 0.5
        polemass_length = masspole * l
        return new(0.0, 0.0, 0.0, 0.0,
            9.8, total_mass, l, polemass_length, 10.0, 0.02,
            12 * 2 * pi / 360, 2.4
        )
    end
end

function reset!(env::CartPoleEnv)
    env.x = rand() * 0.1 - 0.05
    env.x_dot = rand() * 0.1 - 0.05
    env.theta = rand() * 0.1 - 0.05
    env.theta_dot = rand() * 0.1 - 0.05
    return env
end

function step!(env::CartPoleEnv, action::Int)
    # Action 1 = Push Left, Action 2 = Push Right
    force = (action == 2) ? env.force_mag : -env.force_mag

    costheta = cos(env.theta)
    sintheta = sin(env.theta)

    temp = (force + env.polemass_length * env.theta_dot^2 * sintheta) / env.total_mass
    thetaacc = (env.gravity * sintheta - costheta * temp) / (env.length * (4.0/3.0 - 0.1 * costheta^2 / env.total_mass))
    xacc = temp - env.polemass_length * thetaacc * costheta / env.total_mass

    env.x += env.tau * env.x_dot
    env.x_dot += env.tau * xacc
    env.theta += env.tau * env.theta_dot
    env.theta_dot += env.tau * thetaacc

    done = env.x < -env.x_threshold ||
           env.x > env.x_threshold ||
           env.theta < -env.theta_threshold_radians ||
           env.theta > env.theta_threshold_radians

    return done
end

# -----------------------------------------------------------------------------
# 2. Binarization (Thermometer Encoding)
# -----------------------------------------------------------------------------
function get_thresholds()
    # Denser thresholds near 0 for angle (theta) and angular velocity (theta_dot)
    # to provide higher precision for stability.
    t_x = range(-2.4, 2.4, length=12)
    t_xd = range(-2.0, 2.0, length=12)

    # Non-linear distribution for angle
    t_th = Float64[-0.2, -0.15, -0.1, -0.08, -0.05, -0.02, 0.0, 0.02, 0.05, 0.08, 0.1, 0.15, 0.2]

    # Non-linear distribution for angular velocity
    t_thd = Float64[-2.0, -1.5, -1.0, -0.5, -0.2, -0.1, 0.0, 0.1, 0.2, 0.5, 1.0, 1.5, 2.0]

    return t_x, t_xd, t_th, t_thd
end

const THRESHOLDS = get_thresholds()

# Helper to fix vec(::Float64) error and return raw bits
function bool_bits(val::Float64, thresholds)
    return collect(booleanize([val], thresholds...))
end

function encode_state(env::CartPoleEnv)
    bits = vcat(
        bool_bits(env.x, THRESHOLDS[1]),
        bool_bits(env.x_dot, THRESHOLDS[2]),
        bool_bits(env.theta, THRESHOLDS[3]),
        bool_bits(env.theta_dot, THRESHOLDS[4])
    )

    # Pad to multiple of 64 for SIMD safety
    rem_bits = length(bits) % 64
    if rem_bits != 0
        append!(bits, falses(64 - rem_bits))
    end

    return TMInput(bits)
end

# -----------------------------------------------------------------------------
# 3. Training Loop
# -----------------------------------------------------------------------------

function run_rl()
    println("--- Tsetlin Machine CartPole RL (Optimized) ---")

    env = CartPoleEnv()
    dummy_input = encode_state(env)
    println("State Vector Size (padded): $(length(dummy_input)) bits")

    # Hyperparameters
    # Increased Clause count for better capacity.
    # LF (Fault Tolerance) ensures clauses are fuzzy enough to generalize.
    CLAUSES = 2000
    T = 30
    S = 100.0
    L = 50
    LF = 15

    tm = TMClassifier(dummy_input, [1, 2], CLAUSES, T, round(Int, S), L=L, LF=LF, include_limit=40)

    EPISODES = 20000
    MAX_STEPS = 500

    epsilon = 0.5
    decay = 0.99
    min_epsilon = 0.01

    # "Learning Rate": Probability of applying a training update.
    # This prevents one noisy sample from overwriting stable logic instantly.
    update_p = 0.35

    scores = Int[]
    best_avg_score = 0.0

    for episode in 1:EPISODES
        reset!(env)
        steps = 0
        done = false
        history = Vector{Tuple{TMInput, Int}}()

        while !done && steps < MAX_STEPS
            steps += 1

            state_tm = encode_state(env)
            predicted_action = predict(tm, state_tm)

            # Epsilon-Greedy
            action = predicted_action
            is_random = false
            if rand() < epsilon
                action = rand([1, 2])
                is_random = true
            end

            push!(history, (state_tm, action))
            done = step!(env, action)

            # --- Online Feedback ---

            if done && steps < MAX_STEPS
                # FAILURE: Train opposite action
                # We punish the last few steps heavily
                punishment_steps = min(length(history), 6)
                for i in 0:(punishment_steps-1)
                    s_hist, a_hist = history[end - i]
                    corrective_target = (a_hist == 1) ? 2 : 1

                    # Always apply punishment (high priority)
                    train!(tm, s_hist, corrective_target)
                end

            elseif is_random && !done
                # SUCCESSFUL EXPLORATION:
                # Only reinforce if the resulting state is actually stable.
                # If we are leaning dangerously (abs(theta) > 0.1), don't reinforce random moves.
                if abs(env.theta) < 0.1 && action != predicted_action
                    if rand() < update_p
                        train!(tm, state_tm, action)
                    end
                end
            end
        end

        epsilon = max(min_epsilon, epsilon * decay)
        push!(scores, steps)

        if episode % 25 == 0
            avg_score = mean(scores[max(1, end-25):end])
            best_avg_score = max(best_avg_score, avg_score)
            @printf("Ep %4d | Avg: %6.1f | Best Avg: %6.1f | Eps: %.3f\n",
                episode, avg_score, best_avg_score, epsilon)

            if avg_score > 300
                println(">>> Solved! (Avg score > 300)")
                break
            end
        end
    end

    # -------------------------------------------------------------------------
    # Demonstrate
    # -------------------------------------------------------------------------
    println("\nRunning demonstration...")
    reset!(env)
    steps = 0
    done = false
    while !done && steps < 10000
        state_tm = encode_state(env)
        action = predict(tm, state_tm)
        done = step!(env, action)
        steps += 1

        # ASCII Visualization
        bar = [" " for _ in 1:41]
        mid = 21
        pos = clamp(mid + round(Int, env.theta * 50), 1, 41)
        bar[mid] = "." # Center marker
        bar[pos] = "O" # Pole top
        print("\r[$(join(bar))] Step: $steps | Theta: $(round(env.theta, digits=3))")
        sleep(0.015)
    end
    println("\n\nFinal run steps: $steps")
end

run_rl()