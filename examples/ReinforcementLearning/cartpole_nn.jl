# =============================================================================
# SETUP
# =============================================================================
using Random
using Printf
using Statistics
using Logging
using TensorBoardLogger
using Flux

# =============================================================================
# 1. THE ENVIRONMENT
# =============================================================================
mutable struct DodgerEnv
    grid_h::Int
    grid_w::Int
    player_x::Int
    rocks::Vector{Tuple{Int, Int}}
    score::Int
    function DodgerEnv(); return new(12, 7, 4, [], 0); end
end

function reset!(env::DodgerEnv)
    env.player_x = 4; empty!(env.rocks); env.score = 0; return env
end

function spawn_rock!(env::DodgerEnv)
    if rand() < 0.45
        push!(env.rocks, (rand(1:env.grid_w), env.grid_h))
    end
end

function step!(env::DodgerEnv, action::Int)
    if action == 1 && env.player_x > 1; env.player_x -= 1;
    elseif action == 3 && env.player_x < env.grid_w; env.player_x += 1; end

    for (rx, ry) in env.rocks
        if rx == env.player_x && ry == 1; return true; end
    end

    next_rocks = Tuple{Int, Int}[]
    collision = false
    for (rx, ry) in env.rocks
        next_y = ry - 1
        if next_y == 1 && rx == env.player_x; collision = true; end
        if next_y > 0; push!(next_rocks, (rx, next_y)); end
    end
    env.rocks = next_rocks

    if !collision; spawn_rock!(env); env.score += 1; end
    return collision
end

# =============================================================================
# 2. STATE ENCODING
# =============================================================================
function get_state_vector(env::DodgerEnv)
    features = Float32[]
    offsets = -2:2

    function check_rocks(y_min, y_max)
        res = Float32[]
        for off in offsets
            tx = env.player_x + off
            val = 0.0f0
            if tx >= 1 && tx <= env.grid_w
                for (rx, ry) in env.rocks
                    if rx == tx && ry >= y_min && ry <= y_max
                        val = 1.0f0; break
                    end
                end
            end
            push!(res, val)
        end
        return res
    end

    append!(features, check_rocks(1, 1))      # Kill Zone
    append!(features, check_rocks(2, 3))      # Near
    append!(features, check_rocks(4, 7))      # Far
    push!(features, env.player_x == 1 ? 1.0f0 : 0.0f0)
    push!(features, env.player_x == env.grid_w ? 1.0f0 : 0.0f0)

    return features
end

# =============================================================================
# 3. NEURAL NETWORK HELPERS
# =============================================================================

function build_model(input_dim::Int, output_dim::Int)
    return Chain(
        Dense(input_dim, 64, relu),
        Dense(64, 64, relu),
        Dense(64, output_dim)
    )
end

mutable struct ReplayBuffer
    capacity::Int
    memory::Vector{Any}
    ptr::Int
    function ReplayBuffer(cap::Int); new(cap, [], 1); end
end

function push_memory!(rb::ReplayBuffer, transition)
    if length(rb.memory) < rb.capacity; push!(rb.memory, transition);
    else; rb.memory[rb.ptr] = transition; rb.ptr = (rb.ptr % rb.capacity) + 1; end
end

function sample_batch(rb::ReplayBuffer, batch_size::Int)
    return rb.memory[rand(1:length(rb.memory), batch_size)]
end

# =============================================================================
# 4. MAIN TRAINING LOOP (MODERN FLUX)
# =============================================================================

function run_dodger_dqn()
    println("--- Deep Q-Network Dodger (Flux.jl v0.14+ Explicit) ---")

    # Logger setup (Avoid wrapping the whole loop)
    logger = TBLogger("tsetlin_logs/dqn_run", min_level=Logging.Info)

    env = DodgerEnv()
    s_dim = length(get_state_vector(env))
    a_dim = 3

    EPISODES = 50000
    BATCH_SIZE = 64
    GAMMA = 0.95f0
    LR = 0.001
    SYNC_FREQ = 500

    epsilon = 1.0
    epsilon_min = 0.05
    epsilon_decay = 0.9995

    # 1. Initialize Model
    policy_net = build_model(s_dim, a_dim)
    target_net = deepcopy(policy_net)

    # 2. NEW: Setup Optimizer State explicitly
    # This stores momentum/velocity for Adam
    opt_state = Flux.setup(Flux.Adam(LR), policy_net)

    memory = ReplayBuffer(20000)
    scores = Int[]
    global_step = 0

    for episode in 1:EPISODES
        reset!(env)
        state = get_state_vector(env)
        done = false

        while !done
            global_step += 1

            # Action Selection
            if rand() < epsilon
                action = rand(1:a_dim)
            else
                q_values = policy_net(state)
                action = argmax(q_values)
            end

            died = step!(env, action)
            next_state = get_state_vector(env)
            reward = died ? -1.0f0 : 0.1f0
            done = died

            push_memory!(memory, (state, action, reward, next_state, done))
            state = next_state

            # Training Step
            if length(memory.memory) > BATCH_SIZE
                minibatch = sample_batch(memory, BATCH_SIZE)

                states_b = hcat([m[1] for m in minibatch]...)
                actions_b = [m[2] for m in minibatch]
                rewards_b = [m[3] for m in minibatch]
                next_states_b = hcat([m[4] for m in minibatch]...)
                dones_b = [m[5] for m in minibatch]

                # Calculate Targets (No gradient needed here)
                target_q_next = target_net(next_states_b)
                max_target_q = maximum(target_q_next, dims=1)

                targets = Float32[]
                for i in 1:BATCH_SIZE
                    if dones_b[i]
                        push!(targets, rewards_b[i])
                    else
                        push!(targets, rewards_b[i] + GAMMA * max_target_q[i])
                    end
                end

                # 3. NEW: Explicit Gradient Calculation
                # We use Flux.withgradient, passing the model 'policy_net'
                val, grads = Flux.withgradient(policy_net) do m
                    # 'm' is the model we are differentiating
                    preds = m(states_b)

                    indices = [CartesianIndex(actions_b[i], i) for i in 1:BATCH_SIZE]
                    relevant_q = preds[indices]

                    Flux.mse(relevant_q, targets)
                end

                # 4. NEW: Explicit Update
                # Pass the optimizer state, the model, and the gradient of the model (grads[1])
                Flux.update!(opt_state, policy_net, grads[1])
            end

            if global_step % SYNC_FREQ == 0
                # Simple sync strategy: overwrite the variable with a fresh copy
                target_net = deepcopy(policy_net)
            end
        end

        if epsilon > epsilon_min; epsilon *= epsilon_decay; end
        push!(scores, env.score)

        if episode % 100 == 0
            avg = mean(scores[max(1, end-100):end])
            max_s = maximum(scores[max(1, end-100):end])
            @printf("Ep %4d | Avg: %6.1f | Max: %3d | Eps: %.2f\n", episode, avg, max_s, epsilon)

            with_logger(logger) do
                @info "metrics" avg_score=avg max_score=max_s epsilon=epsilon episode=episode
            end
        end
    end

    # Demo
    println("\nRunning Neural Net Demo...")
    sleep(2)
    reset!(env)
    done = false
    while !done
        print("\033[2J\033[H")
        println("=== FLUX DQN MASTER ===")
        println("Score: $(env.score)")
        println("+" * "-"^env.grid_w * "+")
        for y in env.grid_h:-1:1
            row = ""
            for x in 1:env.grid_w
                char = " "
                if y == 1 && x == env.player_x; char = "A"; end
                for (rx, ry) in env.rocks
                    if rx == x && ry == y; char = (char == "A") ? "X" : "O"; end
                end
                row *= char
            end
            println("|" * row * "|")
        end
        println("+" * "-"^env.grid_w * "+")

        q_vals = policy_net(get_state_vector(env))
        action = argmax(q_vals)
        done = step!(env, action)
        sleep(0.06)
    end
    println("Final Score: $(env.score)")
end

run_dodger_dqn()