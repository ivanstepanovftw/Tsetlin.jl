include("../../src/Tsetlin.jl")

using Random
using Printf
using Statistics
using .Tsetlin: TMInput, TMClassifier, train!, predict, booleanize

# -----------------------------------------------------------------------------
# 1. Mountain Car Environment
# -----------------------------------------------------------------------------
mutable struct MountainCarEnv
    pos::Float64
    vel::Float64

    const min_pos::Float64
    const max_pos::Float64
    const max_speed::Float64
    const goal_pos::Float64
    const force::Float64
    const gravity::Float64

    function MountainCarEnv()
        return new(-0.5, 0.0, -1.2, 0.6, 0.07, 0.5, 0.001, 0.0025)
    end
end

function reset!(env::MountainCarEnv)
    env.pos = -0.6 + rand() * 0.2  # Random start at bottom
    env.vel = 0.0
    return env
end

function step!(env::MountainCarEnv, action::Int)
    # Action: 1=Left, 2=Coast, 3=Right (Mapped from 0,1,2 standard)

    # Physics
    # action - 2 results in: 1->-1 (Left), 2->0 (Coast), 3->1 (Right)
    force_dir = (action - 2)

    env.vel += force_dir * env.force - env.gravity * cos(3 * env.pos)
    env.vel = clamp(env.vel, -env.max_speed, env.max_speed)

    env.pos += env.vel
    env.pos = clamp(env.pos, env.min_pos, env.max_pos)

    # Inelastic collision with left wall
    if env.pos == env.min_pos && env.vel < 0
        env.vel = 0
    end

    done = env.pos >= env.goal_pos
    return done
end

# Calculate Mechanical Energy (Potential + Kinetic)
# We use this to guide the agent since the flag is hard to reach initially.
function get_energy(env::MountainCarEnv)
    # Height is sin(3 * pos). Range [-1, 1].
    # Add offset to make potential energy positive-ish for easier calc
    potential = sin(3 * env.pos)
    kinetic = env.vel^2
    return potential + 100 * kinetic # Weight kinetic heavily to encourage speed
end

# -----------------------------------------------------------------------------
# 2. Advanced Binarization
# -----------------------------------------------------------------------------
function get_thresholds()
    # Position: Need resolution at the bottom of the valley (-0.5) and near goal
    t_pos = range(-1.2, 0.6, length=20)

    # Velocity: Crucial. Need high resolution around 0 to detect direction changes
    # We use a non-linear distribution to focus on small speeds
    t_vel = sort(vcat(
        range(-0.07, -0.01, length=5),
        range(-0.005, 0.005, length=10), # High detail near zero
        range(0.01, 0.07, length=5)
    ))
    return t_pos, t_vel
end

const THRESHOLDS = get_thresholds()

function bool_bits(val::Float64, thresholds)
    return collect(booleanize([val], thresholds...))
end

function encode_state(env::MountainCarEnv)
    bits = vcat(
        bool_bits(env.pos, THRESHOLDS[1]),
        bool_bits(env.vel, THRESHOLDS[2])
    )

    # Pad to 64-bit alignment for Tsetlin.jl SIMD
    rem_bits = length(bits) % 64
    if rem_bits != 0
        append!(bits, falses(64 - rem_bits))
    end
    return TMInput(bits)
end

# -----------------------------------------------------------------------------
# 3. Training Loop with Energy Shaping
# -----------------------------------------------------------------------------

function run_mountain_car()
    println("--- Tsetlin Machine Mountain Car (Energy Shaping) ---")

    env = MountainCarEnv()
    dummy = encode_state(env)
    println("State Bits: $(length(dummy))")

    # Hyperparameters
    # We need complex clauses to learn "If Pos is X AND Vel is + -> Push Right"
    CLAUSES = 300
    T = 60
    S = 15.0
    L = 100
    LF = 20

    # Classes: 1=Left, 2=Coast, 3=Right
    tm = TMClassifier(dummy, [1, 2, 3], CLAUSES, T, round(Int, S), L=L, LF=LF, include_limit=50)

    EPISODES = 1000
    MAX_STEPS = 200 # Standard MountainCar limit

    epsilon = 0.9 # Start with high exploration
    min_epsilon = 0.05
    decay = 0.995

    # Probability to learn from an energy gain event
    learn_p = 0.5

    scores = Int[]
    success_count = 0

    for episode in 1:EPISODES
        reset!(env)

        # Start "Coast" to get initial energy reading
        prev_energy = get_energy(env)

        steps = 0
        done = false
        max_height = -1.2

        while !done && steps < MAX_STEPS
            steps += 1

            # 1. State
            state_tm = encode_state(env)

            # 2. Action
            pred_action = predict(tm, state_tm)
            action = pred_action

            # Explore
            if rand() < epsilon
                action = rand([1, 2, 3])
            end

            # 3. Step
            done = step!(env, action)
            max_height = max(max_height, env.pos)

            # 4. Energy Feedback
            current_energy = get_energy(env)
            delta_E = current_energy - prev_energy
            prev_energy = current_energy

            # 5. Training Logic
            if done
                # --- GOAL REACHED ---
                # Massive reinforcement for the final action
                for _ in 1:5
                    train!(tm, state_tm, action)
                end
            else
                # Energy Shaping
                if delta_E > 0.0001
                    # Gained Energy -> Good!
                    # If we predicted this, great. If we explored and found this, learn it.
                    if rand() < learn_p
                        train!(tm, state_tm, action)
                    end
                elseif delta_E < -0.0001
                    # Lost Energy -> Bad!
                    # If we actively chose this (or predicted it), punish it.
                    # Punishment in Multi-Class TM: Train a DIFFERENT class.
                    if rand() < learn_p
                        # Pick a target that is NOT the current action
                        # Logic: If 1 (Left) was bad, try 3 (Right).
                        # We specifically avoid Coast (2) as a target to encourage active driving.
                        bad_action = action

                        target = (bad_action == 1) ? 3 : 1

                        train!(tm, state_tm, target)
                    end
                end
            end
        end

        # Logging & Stats
        epsilon = max(min_epsilon, epsilon * decay)

        # In MountainCar, score is negative steps (closer to 0 is better).
        # But here we track steps to solve.
        if done
            push!(scores, steps)
            success_count += 1
        else
            push!(scores, MAX_STEPS)
        end

        if episode % 50 == 0
            # Calculate success rate in last 50
            wins = count(x -> x < MAX_STEPS, scores[max(1, end-50):end])
            avg_steps = mean(scores[max(1, end-50):end])

            @printf("Ep %4d | Avg Steps: %5.1f | Wins: %2d/50 | Max H: %5.2f | Eps: %.2f\n",
                episode, avg_steps, wins, max_height, epsilon)

            if wins > 40
                println(">>> Converged! (High success rate)")
                break
            end
        end
    end

    # -------------------------------------------------------------------------
    # Visualization
    # -------------------------------------------------------------------------
    println("\nRunning demonstration...")
    reset!(env)
    steps = 0
    done = false
    while !done && steps < 500
        state_tm = encode_state(env)
        action = predict(tm, state_tm)
        done = step!(env, action)
        steps += 1

        # ASCII Hill
        # Map pos -1.2 to 0.6 into width 60
        w = 60
        norm = (env.pos - env.min_pos) / (env.max_pos - env.min_pos)
        idx = clamp(round(Int, norm * w), 1, w)

        line = collect(repeat(" ", w))
        # Draw slope approximation (cos curve)
        h = sin(3 * env.pos)
        char = h > 0 ? "^" : "v"

        line[idx] = "O" # Car

        # Add flag at end
        line[end] = "P"

        act_str = action == 1 ? "<<" : (action == 3 ? ">>" : "--")

        print("\r$(join(line)) [$(act_str)] Steps: $steps")
        sleep(0.02)
    end
    println("\nFinished.")
end

run_mountain_car()