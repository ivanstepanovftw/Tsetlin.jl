include("../../src/Tsetlin.jl")

using Random
using Printf
using Statistics
using Base.Threads
using .Tsetlin: TMInput, TMClassifier, train!, predict, booleanize

# -----------------------------------------------------------------------------
# 1. Physics Engine
# -----------------------------------------------------------------------------
const FPS = 50

mutable struct LunarEnv
    x::Float64
    y::Float64
    vx::Float64
    vy::Float64
    angle::Float64
    v_angle::Float64

    fuel::Float64
    ground_contact::Bool

    # Terrain
    terrain_x::Vector{Float64}
    terrain_y::Vector{Float64}
    helipad_x1::Float64
    helipad_x2::Float64

    # Constants
    const main_engine_power::Float64
    const side_engine_power::Float64
    const gravity::Float64

    function LunarEnv()
        # Procedural terrain
        tx = collect(range(-1.0, 1.0, length=20))
        ty = [sin(x * 6) * 0.15 - 0.5 for x in tx] # Smoother terrain

        # Flatten center
        pad_idx_start = 8
        pad_idx_end = 13
        pad_y = -0.5
        for i in pad_idx_start:pad_idx_end
            ty[i] = pad_y
        end

        new(0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, false,
            tx, ty, tx[pad_idx_start], tx[pad_idx_end],
            1.5, 0.3, -0.25) # Slightly stronger gravity/engines
    end
end

function get_terrain_height(env::LunarEnv, x::Float64)
    if x <= env.terrain_x[1]; return env.terrain_y[1]; end
    if x >= env.terrain_x[end]; return env.terrain_y[end]; end

    idx = findfirst(v -> v >= x, env.terrain_x)
    if idx == 1; idx = 2; end
    if isnothing(idx); idx = length(env.terrain_x); end

    x1, y1 = env.terrain_x[idx-1], env.terrain_y[idx-1]
    x2, y2 = env.terrain_x[idx], env.terrain_y[idx]

    ratio = (x - x1) / (x2 - x1)
    return y1 + ratio * (y2 - y1)
end

function reset!(env::LunarEnv)
    env.x = (rand() - 0.5) * 0.5
    env.y = 1.1
    env.vx = (rand() - 0.5) * 0.3
    env.vy = -0.05
    env.angle = (rand() - 0.5) * 0.1
    env.v_angle = 0.0
    env.fuel = 1.0
    env.ground_contact = false
    return env
end

function step!(env::LunarEnv, action::Int)
    # 1=None, 2=Main, 3=Left, 4=Right
    if env.fuel <= 0; action = 1; end

    dt = 1.0 / FPS

    acc_x = 0.0
    acc_y = env.gravity
    acc_rot = 0.0

    # Engines
    if action == 2 # Main
        acc_x += sin(env.angle) * env.main_engine_power
        acc_y += cos(env.angle) * env.main_engine_power
        env.fuel -= 0.003
    elseif action == 3 # Left Engine -> Push Right
        acc_rot -= env.side_engine_power
        acc_x += cos(env.angle) * 0.05
        env.fuel -= 0.001
    elseif action == 4 # Right Engine -> Push Left
        acc_rot += env.side_engine_power
        acc_x -= cos(env.angle) * 0.05
        env.fuel -= 0.001
    end

    env.vx += acc_x * dt
    env.vy += acc_y * dt
    env.v_angle += acc_rot * dt

    # Drag
    env.vx *= 0.99
    env.vy *= 0.99
    env.v_angle *= 0.95

    env.x += env.vx * dt
    env.y += env.vy * dt
    env.angle += env.v_angle * dt

    # Collision
    ground_y = get_terrain_height(env, env.x)

    crashed = false
    landed = false

    if env.y <= ground_y + 0.05
        env.y = ground_y + 0.05
        env.ground_contact = true
        env.vx = 0; env.vy = 0; env.v_angle = 0

        speed = sqrt(env.vx^2 + env.vy^2)
        tilt = abs(env.angle)
        on_pad = env.x > env.helipad_x1 && env.x < env.helipad_x2

        # Strict landing requirements
        if speed < 0.3 && tilt < 0.25 && on_pad
            landed = true
        else
            crashed = true
        end
    end

    if abs(env.x) > 1.0 || env.y > 1.4
        crashed = true
    end

    return (crashed || landed), crashed, landed
end

# -----------------------------------------------------------------------------
# 2. Heuristic Instructor (The Physics Oracle)
# -----------------------------------------------------------------------------
function get_heuristic_action(env::LunarEnv)
    # Emergency Stabilization
    if env.v_angle > 0.15; return 3; end # Spin Left -> Fire Left
    if env.v_angle < -0.15; return 4; end
    if env.angle > 0.3; return 3; end
    if env.angle < -0.3; return 4; end

    # Descent Control
    # If falling fast, slow down
    if env.vy < -0.35; return 2; end

    # Horizontal guidance (only if altitude safe)
    if env.y > -0.2
        if env.x < -0.1 && env.vx < 0.2; return 3; end # Go Right (Fire Left)
        if env.x > 0.1 && env.vx > -0.2; return 4; end # Go Left (Fire Right)
    end

    # Soft Landing (Hover near ground)
    ground_dist = env.y - get_terrain_height(env, env.x)
    if ground_dist < 0.4 && env.vy < -0.15
        return 2
    end

    return 1
end

# -----------------------------------------------------------------------------
# 3. Enhanced Encoding
# -----------------------------------------------------------------------------
function get_thresholds()
    t_v = sort(unique(vcat(range(-0.8, -0.1, length=6), range(-0.1, 0.1, length=12), range(0.1, 0.8, length=6))))
    t_angle = range(-0.5, 0.5, length=16)
    t_pos = range(-1.0, 1.0, length=16)
    # Height is crucial: Logarithmic scale near 0
    t_h = [0.05, 0.1, 0.2, 0.3, 0.5, 0.7, 1.0]
    return t_pos, t_h, t_v, t_angle
end
const THRESHOLDS = get_thresholds()

function bool_bits(val::Float64, thresholds)
    return collect(booleanize([val], thresholds...))
end

function encode_state(env::LunarEnv)
    ground_y = get_terrain_height(env, env.x)
    h = env.y - ground_y

    bits = vcat(
        bool_bits(env.x, THRESHOLDS[1]),
        bool_bits(h, THRESHOLDS[2]),        # Relative Altitude!
        bool_bits(env.vx, THRESHOLDS[3]),
        bool_bits(env.vy, THRESHOLDS[3]),   # Same scale for vx/vy
        bool_bits(env.angle, THRESHOLDS[4]),
        bool_bits(env.v_angle, THRESHOLDS[3]),
        [env.ground_contact]
    )

    rem_bits = length(bits) % 64
    if rem_bits != 0; append!(bits, falses(64 - rem_bits)); end
    return TMInput(bits)
end

# -----------------------------------------------------------------------------
# 4. Training
# -----------------------------------------------------------------------------
function run_lunar_lander()
    println("--- Tsetlin Machine Lunar Lander (Oracle Optimized) ---")

    env = LunarEnv()
    dummy = encode_state(env)
    println("State Bits: $(length(dummy))")

    # Hyperparameters
    CLAUSES = 400
    T = 40
    S = 8.0
    L = 60
    LF = 15

    tm = TMClassifier(dummy, [1, 2, 3, 4], CLAUSES, T, round(Int, S), L=L, LF=LF, include_limit=40)

    EPISODES = 2000

    # Start with heavy guidance, taper off
    epsilon = 0.5
    instructor_p = 0.7

    # Stochastic update probability (prevents thrashing)
    update_p = 0.25

    scores = Float64[]

    for episode in 1:EPISODES
        reset!(env)
        done = false
        steps = 0
        history = Vector{Tuple{TMInput, Int}}()

        while !done && steps < 600
            steps += 1
            state_tm = encode_state(env)

            pred = predict(tm, state_tm)

            # Action Selection
            action = pred

            # Epsilon Greedy
            if rand() < epsilon
                action = rand([1, 2, 3, 4])
            end

            # Instructor Override (Guidance)
            oracle_action = get_heuristic_action(env)
            if rand() < instructor_p
                action = oracle_action
            end

            push!(history, (state_tm, action))
            done, crashed, landed = step!(env, action)

            # --- FEEDBACK ---

            if done
                if landed
                    # REWARD: Train the trajectory
                    # Train heavily on the final approach
                    for (s, a) in history[max(1, end-60):end]
                        # Verify with Oracle: Did we land via luck or skill?
                        # Only train if Oracle agrees OR if we landed successfully despite oracle
                        # Actually, if we landed, it IS correct.
                        train!(tm, s, a)
                    end
                    push!(scores, 100.0)
                else
                    # CRASH: ORACLE CORRECTION
                    # Instead of random punishment, ask Oracle what we SHOULD have done
                    punish_len = min(length(history), 15)

                    # Re-simulate physics logic for the crash states
                    # Note: We can't re-sim physics exactly without resetting env,
                    # but we can ask the get_heuristic_action() what it thinks of the state S

                    # We stored state S. But S is TMInput (bits). We lost the floats.
                    # However, we simply need to train the TM to match the Oracle's policy.
                    # But the Oracle needs Floats.
                    # Workaround: We can't ask Oracle about history S.
                    # Strategy: We assume the ACTION taken was wrong.
                    # But knowing the "Right" action is hard without floats.

                    # Better Strategy: Online Oracle Training (Active Teaching)
                    # (See below block)
                    push!(scores, -100.0)
                end
            else
                # ONLINE TEACHING (The Secret Sauce)
                # At every step, if the TM disagrees with the Oracle, teach the TM.
                # This clones the Oracle's physics knowledge into the clauses.

                if pred != oracle_action
                    # Only update occasionally to avoid overfitting
                    if rand() < update_p
                        train!(tm, state_tm, oracle_action)
                    end
                end
            end
        end

        # Decay
        epsilon *= 0.995
        instructor_p *= 0.992 # Slowly remove the training wheels

        if episode % 50 == 0
            landings = count(x -> x > 0, scores[max(1, end-50):end])
            @printf("Ep %4d | Landings: %2d/50 | Eps: %.2f | Inst: %.2f\n",
                episode, landings, epsilon, instructor_p)

            if landings >= 45 && instructor_p < 0.1
                println(">>> Mastered Flight!")
                break
            end
        end
    end

    visualize_landing(env, tm)
end

function visualize_landing(env, tm)
    println("\nVisualizing...")
    reset!(env)
    done = false
    steps = 0
    W, H = 60, 20

    while !done && steps < 500
        steps += 1
        state_tm = encode_state(env)
        action = predict(tm, state_tm)
        done, crashed, landed = step!(env, action)

        print("\033[2J\033[H") # Clear
        grid = fill(' ', H, W)

        # Terrain
        for x in 1:W
            wx = (x/W)*2.0 - 1.0
            wy = get_terrain_height(env, wx)
            sy = clamp(H - floor(Int, (wy+0.6)/1.8 * H), 1, H)
            grid[sy, x] = '_'
            if x==W÷2; grid[sy, x] = 'H'; end
        end

        lx = clamp(floor(Int, (env.x+1)/2*W), 1, W)
        ly = clamp(H - floor(Int, (env.y+0.6)/1.8*H), 1, H)

        char = 'A'
        if action==2; char='^'; end
        if action==3; char='<'; end
        if action==4; char='>'; end
        if crashed; char='X'; end
        if landed; char='$'; end
        grid[ly, lx] = char

        for r in 1:H; println(join(grid[r,:])); end
        @printf("H: %.2f | VY: %.2f | ACT: %d\n", env.y, env.vy, action)
        sleep(0.05)
    end
end

run_lunar_lander()