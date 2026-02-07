# ~/p/Tsetlin.jl/examples/nerf/bunny.jl
include("../../src/Tsetlin.jl")

module TexturedBunny
using ..Tsetlin: TMInput, TMClassifier, train!, predict, compile
using GLMakie
using GeometryBasics
using FileIO
using Images
using StaticArrays
using LinearAlgebra
using Random
using Base.Threads
using Printf

# --- Config ---
const RESOLUTION_BITS = 32
const SAMPLES = 200_000
const EPOCHS = 1
const GRID_SIZE = 60
const CLAUSES = 500
const T = 20
const S = 100.0
const PALETTE_SIZE = 32

# --- 1. Robust Data Loading ---
function get_data()
    repo = "https://raw.githubusercontent.com/harzival/stanford_bunny_obj_mtl_jpg/master/"
    work_dir = joinpath(tempdir(), "tsetlin_bunny_v4")
    mkpath(work_dir)

    # Ben Woodley's OBJ expects bunny_tex2.mtl
    remote_names = ["bunny.obj", "bunny.mtl", "bunny.jpg"]
    local_names  = ["bunny.obj", "bunny_tex2.mtl", "bunny.jpg"]

    for i in 1:length(remote_names)
        dest = joinpath(work_dir, local_names[i])
        if !isfile(dest)
            println("Downloading $(remote_names[i])...")
            try
                download(repo * remote_names[i], dest)
            catch e
                @warn "Download failed for $(remote_names[i])"
            end
        end
    end

    # MeshIO loading
    mesh = load(joinpath(work_dir, "bunny.obj"))
    img = load(joinpath(work_dir, "bunny.jpg"))

    return mesh, img
end

# --- 2. Surface Sampling Logic ---
struct TriangleData
    p1::SVector{3, Float64}
    p2::SVector{3, Float64}
    p3::SVector{3, Float64}
    uv1::SVector{2, Float64}
    uv2::SVector{2, Float64}
    uv3::SVector{2, Float64}
end

function extract_triangles(mesh)
    pos = coordinates(mesh)
    uv_raw = texturecoordinates(mesh)
    fcs = faces(mesh)

    # Calculate normalization bounds
    min_p = SVector(Inf, Inf, Inf)
    max_p = SVector(-Inf, -Inf, -Inf)
    for p in pos
        min_p = min.(min_p, p)
        max_p = max.(max_p, p)
    end
    scale = max_p .- min_p
    norm_p(p) = SVector{3, Float64}((p .- min_p) ./ scale .* 0.8 .+ 0.1)

    tris = Vector{TriangleData}()

    # Handle the fact that uv_raw might be a FaceView (indexed by face)
    # or a Vector (indexed by vertex)
    is_faceview = uv_raw isa GeometryBasics.FaceView

    for i in 1:length(fcs)
        f = fcs[i] # The face object

        # Vertex positions (always indexed by face contents)
        tp1 = norm_p(pos[f[1]])
        tp2 = norm_p(pos[f[2]])
        tp3 = norm_p(pos[f[3]])

        # UVs
        local u1, u2, u3
        if is_faceview
            # FaceView has its own faces array - use index i to get the UV face
            uv_face = uv_raw.faces[i]
            u1 = uv_raw.data[uv_face[1]]
            u2 = uv_raw.data[uv_face[2]]
            u3 = uv_raw.data[uv_face[3]]
        else
            # Vector is indexed by vertex indices
            u1, u2, u3 = uv_raw[f[1]], uv_raw[f[2]], uv_raw[f[3]]
        end

        tuv1 = SVector{2, Float64}(u1[1], u1[2])
        tuv2 = SVector{2, Float64}(u2[1], u2[2])
        tuv3 = SVector{2, Float64}(u3[1], u3[2])

        push!(tris, TriangleData(tp1, tp2, tp3, tuv1, tuv2, tuv3))
    end
    return tris
end

function sample_surface(tris::Vector{TriangleData})
    t = rand(tris)
    r1 = sqrt(rand())
    r2 = rand()
    a = 1.0 - r1
    b = r1 * (1.0 - r2)
    c = r1 * r2
    p = a * t.p1 + b * t.p2 + c * t.p3
    uv = a * t.uv1 + b * t.uv2 + c * t.uv3
    return p, uv
end

# --- 3. Colors & Encoding ---
function get_color(img, uv)
    h, w = size(img)
    u, v = clamp(uv[1], 0.0, 1.0), clamp(uv[2], 0.0, 1.0)
    u_idx = clamp(Int(floor(u * (w-1))) + 1, 1, w)
    v_idx = clamp(Int(floor((1.0 - v) * (h-1))) + 1, 1, h)
    return img[v_idx, u_idx]
end

function encode_3d(p::SVector{3, Float64})::TMInput
    bits = BitVector(undef, RESOLUTION_BITS * 3)
    thr = range(0.0, 1.0, length=RESOLUTION_BITS)
    @inbounds for i in 1:3
        off = (i-1) * RESOLUTION_BITS
        val = p[i]
        for b in 1:RESOLUTION_BITS
            bits[off + b] = val > thr[b]
        end
    end
    return TMInput(bits)
end

# --- 4. Dataset Prep ---
function prepare_data(mesh, img)
    tris = extract_triangles(mesh)
    println("Extracted $(length(tris)) triangles.")

    palette_raw = [get_color(img, sample_surface(tris)[2]) for _ in 1:1000]
    palette = RGBf.(unique(palette_raw)[1:min(end, PALETTE_SIZE)])

    X = Vector{TMInput}(undef, SAMPLES)
    Y = Vector{Int}(undef, SAMPLES)

    @threads for i in 1:SAMPLES
        if rand() > 0.4
            p, uv = sample_surface(tris)
            c = RGBf(get_color(img, uv))
            _, p_idx = findmin(pc -> norm([c.r, c.g, c.b] - [pc.r, pc.g, pc.b]), palette)
            X[i] = encode_3d(p .+ randn(SVector{3}) .* 0.004)
            Y[i] = p_idx + 1
        else
            X[i] = encode_3d(SVector{3}(rand(3)))
            Y[i] = 1
        end
    end
    return X, Y, palette
end

# --- 5. Main ---
function main()
    mesh, img = get_data()
    x_train, y_train, palette = prepare_data(mesh, img)

    tm = TMClassifier(x_train[1], y_train, CLAUSES, T, Int(S), L=128, LF=64)

    println("Training Tsetlin Neural Field...")
    train!(tm, x_train, y_train, x_train[1:1000], y_train[1:1000], EPOCHS, index=false)

    tm_c = compile(tm)

    # Visualization
    fig = Figure(size=(1200, 900))
    ax = LScene(fig[1, 1], show_axis=false)

    plot_pts, plot_cols = Observable(Point3f[]), Observable(RGBf[])

    function scan()
        println("Scanning...")
        lin = range(0, 1, length=GRID_SIZE)
        grid = [SVector{3}(x,y,z) for x in lin, y in lin, z in lin]
        flat = vec(grid)
        preds = predict(tm_c, [encode_3d(p) for p in flat])

        res_pts, res_cols = Point3f[], RGBf[]
        for i in eachindex(preds)
            if preds[i] > 1
                push!(res_pts, Point3f(flat[i]...))
                push!(res_cols, palette[preds[i]-1])
            end
        end
        plot_pts[], plot_cols[] = res_pts, res_cols
        println("Found $(length(res_pts)) surface voxels.")
    end

    meshscatter!(ax, plot_pts, color=plot_cols,
                 markersize=1.2/GRID_SIZE, marker=Rect3f(Vec3f(-0.5), Vec3f(1)))

    Button(fig[2, 1], label="Re-Scan") |> b -> on(b.clicks) do _ scan() end

    scan()
    println("Close the window to exit...")
    wait(display(fig))
end

end

TexturedBunny.main()