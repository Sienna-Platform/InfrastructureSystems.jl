# Tests `src/outputs/hdf5_writer.jl`

import HDF5

const _SINGLE_JSON = outputs_fixture("single")
const _NAME = "FlowVariable__Compressor"

# The fixture holds one execution. The writer tests need several.
function _single_meta()
    m = IS.read_outputs_document(_SINGLE_JSON)
    entry = outputs_model(m, "model")
    set_outputs_axis!(
        entry, "execution", _with(outputs_axis(entry, "execution"); count = 7),
    )
    entry.tables[1] = _with(entry.tables[1]; length = 7)
    return m
end

function _fake_axis_data(ax::IS.ComponentAxis)
    n = IS.axis_length(ax)
    nc = length(IS.get_columns(ax))
    ids = repeat(collect(Int64, 1:n)', nc, 1)
    labels = [string("name_", i) for _ in 1:nc, i in 1:n]
    return IS.AxisData(ids, labels)
end

function _fake_axis_data(ax::IS.AggregateAxis)
    n = IS.axis_length(ax)
    return IS.AggregateAxisData(
        [string("name_", i) for i in 1:n],
        [Int64[i] for i in 1:n],
        [["Pipe"] for _ in 1:n],
    )
end

function simulation_axis_data(m)
    d = Dict{Tuple{String, String}, IS.AbstractAxisData}()
    for model in IS.get_models(m), ax in IS.get_axes(model)
        if IS.takes_axis_data(ax)
            d[(IS.get_name(model), IS.axis_name(ax))] = _fake_axis_data(ax)
        end
    end
    return d
end

struct _MockSystem end
function IS.write_system_bundle(::_MockSystem, dir::AbstractString)
    write(joinpath(dir, "marker.txt"), "x")
    return
end

_dtype_zero(::Val{:f64}) = 0.0
_dtype_zero(::Val{:f32}) = 0.0
_dtype_zero(::Val{:i64}) = 0
_dtype_zero(::Val{:i32}) = 0
_dtype_zero(::Val{:bool}) = false

# Zero values for every dataset of `m`, in the form `write_outputs` takes.
function _all_values(m)
    vals = Dict{Tuple{String, String}, Any}()
    for entry in IS.get_models(m), d in IS.get_datasets(entry)
        model = IS.get_name(entry)
        dims = Tuple(IS._dataset_dims(IS._dataset_axes(entry, d)))
        vals[(model, IS.get_name(d))] =
            fill(_dtype_zero(Val(Symbol(d.dtype))), dims)
    end
    return vals
end

_column_fill(c::IS.OutputColumn, n) = _column_fill(Val(Symbol(c.dtype)), n)
_column_fill(::Val{:str}, n) = fill("x", n)
_column_fill(::Val{:f64}, n) = zeros(n)
_column_fill(::Val{:i64}, n) = ones(Int64, n)
_column_fill(::Val{:bool}, n) = falses(n)

# Placeholder columns for every table of `m`.
function _all_tables(m)
    tables = Dict()
    for entry in IS.get_models(m), t in entry.tables
        tables[(IS.get_name(entry), IS.get_name(t))] =
            NamedTuple{Tuple(Symbol(IS.get_name(c)) for c in IS.get_columns(t))}(
                Tuple(_column_fill(c, IS.get_length(t)) for c in IS.get_columns(t)),
            )
    end
    return tables
end

# A bundle writer object for every system of `m`.
_bundle_systems(m) = Dict(uuid => _MockSystem() for uuid in keys(IS.get_systems(m)))

const _ATTACHMENT =
    IS.OutputAttachment(; name = "factors", format = "test_format", format_version = 1)

function _single_meta_with_attachment()
    m = _single_meta()
    i = outputs_model_index(m, "model")
    m.models[i] = _with(m.models[i]; attachments = [_ATTACHMENT])
    return m
end

# Write every dataset, table, and bundle of `m`, but no attachment.
function _write_all_but_attachments!(w, m, dir)
    for ((model, name), v) in _all_values(m)
        IS.write_values!(w, model, name, v)
    end
    for ((model, name), cols) in _all_tables(m)
        IS.write_table!(w, model, name, cols)
    end
    for name in values(IS.get_systems(m))
        mkpath(joinpath(dir, name))
    end
    return
end

function _write_marker!(g::HDF5.Group)
    g["marker"] = Int64[1, 2, 3]
    HDF5.attributes(g)["format_version"] = 1
    return
end

_fail_inside(::HDF5.Group) = error("attachment producer failed")

@testset "outputs writer: one-shot write then raw read with HDF5" begin
    m = _single_meta()
    dir = mktempdir()
    vals = rand(48, 76, 7)
    IS.write_outputs(dir, m; axis_data = simulation_axis_data(m),
        values = merge(_all_values(m), Dict(("model", _NAME) => vals)),
        tables = _all_tables(m), systems = _bundle_systems(m))
    @test isfile(joinpath(dir, "outputs.json")) && isfile(joinpath(dir, "outputs.h5"))
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r") do f
        ds = f["/model/datasets/FlowVariable__Compressor"]
        @test size(ds) == (48, 76, 7)
        @test HDF5.get_chunk(ds) == (48, 76, 1)
        @test read(ds) == vals
        @test size(f["/model/axes/Compressor/labels"]) == (1, 76)
        @test size(f["/model/axes/CompressorReserve__Compressor/labels"]) == (2, 152)
        @test size(f["/model/axes/CompressorReserve__Compressor/ids"]) == (2, 152)
        @test length(f["/model/axes/execution/timestamps"]) == 7
    end
    m2 = IS.read_outputs_document(joinpath(dir, "outputs.json"))
    @test IS.get_status(m2) == IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "outputs writer: incremental append, unwritten reads NaN" begin
    m = _single_meta()
    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
    @test IS.get_status(IS.read_outputs_document(joinpath(dir, "outputs.json"))) ==
          IS.Simulation.RunStatus.RUNNING
    IS.write_execution!(w, "model", _NAME, fill(2.0, 48, 76), 3)
    IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r") do f
        a = read(f["/model/datasets/FlowVariable__Compressor"])
        @test all(a[:, :, 3] .== 2.0)
        @test all(isnan, a[:, :, 1])
    end
end

@testset "outputs writer: append bounds" begin
    m = _single_meta()
    w = IS.open_outputs_writer(mktempdir(), m; axis_data = simulation_axis_data(m))
    @test_throws ArgumentError IS.write_execution!(w, "model", _NAME, fill(1.0, 48, 76), 8)
    @test_throws ArgumentError IS.write_execution!(w, "model", _NAME, fill(1.0, 47, 76), 1)
    @test_throws ArgumentError IS.write_execution!(
        w, "model", "Nope", fill(1.0, 48, 76), 1)
    IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
    @test_throws ArgumentError IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
end

@testset "outputs writer: axis data shape is checked before any write" begin
    m = _single_meta()
    ad = simulation_axis_data(m)
    ad[("model", "Compressor")] =
        IS.AxisData(zeros(Int64, 1, 75), fill("x", 1, 75), DateTime[])
    dir = mktempdir()
    @test_throws ArgumentError IS.open_outputs_writer(dir, m; axis_data = ad)
    @test !isfile(joinpath(dir, "outputs.h5"))
end

@testset "outputs writer: tables write one dataset per column" begin
    m = _single_meta()
    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
    IS.write_table!(w, "model", "optimizer_stats",
        (execution = collect(1:7), objective_value = rand(7),
            termination_status = fill(1, 7), solve_time = rand(7)))
    @test_throws ArgumentError IS.write_table!(w, "model", "optimizer_stats",
        (execution = collect(1:6), objective_value = rand(6),
            termination_status = fill(1, 6), solve_time = rand(6)))
    IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r") do f
        @test length(read(f["/model/tables/optimizer_stats/objective_value"])) == 7
    end
end

@testset "outputs writer: epoch ms and bundle hook" begin
    @test IS.timestamps_epoch_ms([DateTime(1970, 1, 1, 0, 0, 1)]) == [1000]
    @test_throws ArgumentError IS.write_system_bundle(1, mktempdir())
end

@testset "outputs writer: axis data names are exact" begin
    m = _single_meta()
    ad = simulation_axis_data(m)
    ad[("model", "horizon")] = IS.AxisData()
    @test_throws ArgumentError IS.open_outputs_writer(mktempdir(), m; axis_data = ad)
    ad = simulation_axis_data(m)
    ad[("model", "nope")] = IS.AxisData()
    @test_throws ArgumentError IS.open_outputs_writer(mktempdir(), m; axis_data = ad)
    ad = simulation_axis_data(m)
    delete!(ad, ("model", "Compressor"))
    @test_throws ArgumentError IS.open_outputs_writer(mktempdir(), m; axis_data = ad)
end

function _with_dataset(m, f)
    m2 = deepcopy(m)
    entry = outputs_model(m2, "model")
    entry.datasets[1] = f(entry.datasets[1])
    return m2
end

@testset "outputs writer: bad layout fails before any file exists" begin
    m = _single_meta()
    ad = simulation_axis_data(m)
    d0 = IS.get_datasets(outputs_model(m, "model"))[1]
    mk(; dtype = d0.dtype, fill_value = d0.fill_value, filters = d0.filters) =
        _with_dataset(
            m,
            d -> _with(d; dtype = dtype, fill_value = fill_value, filters = filters),
        )
    for bad in (
        mk(; fill_value = 1.5, dtype = "i64"),
        mk(; filters = ["lz4"]),
        mk(; filters = ["deflate:0"]),
        mk(; filters = ["deflate:10"]),
        mk(; filters = ["deflate:x"]),
    )
        dir = joinpath(mktempdir(), "out")
        @test_throws InfrastructureOutputSchemas.SchemaValidationError IS.open_outputs_writer(
            dir, bad; axis_data = ad)
        @test !ispath(dir)
    end
    @test_throws r"/fill_value: type" IS.open_outputs_writer(
        mktempdir(),
        mk(; fill_value = 1.5, dtype = "i64");
        axis_data = ad)
end

@testset "outputs writer: a value that JSON cannot hold fails before any file exists" begin
    m = _single_meta()
    ad = simulation_axis_data(m)
    with_annotation(value) =
        d -> _with(d; annotations = Dict{String, IS.AnnotationValue}("weight" => value))
    for (f, message) in (
        (d -> _with(d; fill_value = NaN), "fill_value is NaN"),
        (d -> _with(d; fill_value = -Inf), "fill_value is -Inf"),
        (with_annotation(NaN), "annotation \"weight\" is NaN"),
        (with_annotation(Inf), "annotation \"weight\" is Inf"),
    )
        bad = _with_dataset(m, f)
        expected = "model model: dataset $_NAME: $message"
        @test_throws ArgumentError IS.validate_document(bad)
        @test_throws expected IS.validate_document(bad)
        dir = joinpath(mktempdir(), "out")
        @test_throws expected IS.open_outputs_writer(dir, bad; axis_data = ad)
        @test !ispath(dir)
    end
end

@testset "outputs writer: axis timestamps follow the declared step" begin
    sim = IS.read_outputs_document(outputs_fixture("simulation"))
    for (m, model, key) in (
        (_single_meta(), "model", "execution"),
        (sim, "Emulate", "time"),
        (sim, "Plan", "execution"),
    )
        dir = joinpath(mktempdir(), "out")
        w = IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
        for name in values(IS.get_systems(m))
            mkpath(joinpath(dir, name))
        end
        IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
        a = IS.open_outputs_reader(dir)
        axis = IS.get_axis(a, model, key)
        @test IS.get_timestamps(IS.read_axis_data(a, model, key)) ==
              IS.axis_timestamps(axis)
        @test !isempty(IS.axis_timestamps(axis))
        if model == "Emulate"
            @test IS.get_timestamps(IS.read_axis_data(a, model, key))[1:2] ==
                  [DateTime(2024, 1, 1, 0, 0), DateTime(2024, 1, 1, 0, 5)]
        end
    end
end

@testset "outputs writer: a time axis takes no axis data" begin
    doc = _single_meta()
    axis_data = simulation_axis_data(doc)
    axis_data[("model", "execution")] = IS.AxisData([DateTime(2024, 1, 1)])
    dir = mktempdir()
    @test_throws r"axis \"execution\" takes no axis data" IS.open_outputs_writer(
        dir, doc; axis_data = axis_data,
    )
    @test !isfile(joinpath(dir, "outputs.json"))
    @test !isfile(joinpath(dir, "outputs.h5"))
end

@testset "outputs writer: a zero-length component axis keeps its ids" begin
    m = _single_meta()
    entry = outputs_model(m, "model")
    set_outputs_axis!(
        entry, "Compressor", _with(outputs_axis(entry, "Compressor"); length = 0),
    )
    dir = mktempdir()
    IS.write_outputs(dir, m; axis_data = simulation_axis_data(m), values = _all_values(m),
        tables = _all_tables(m), systems = _bundle_systems(m))
    a = IS.open_outputs_reader(dir)
    @test size(IS.get_ids(IS.read_axis_data(a, "model", "Compressor"))) == (1, 0)
    @test size(IS.get_labels(IS.read_axis_data(a, "model", "Compressor"))) == (1, 0)
end

struct _FailingSystem end
function IS.write_system_bundle(::_FailingSystem, ::AbstractString)
    error("bundle boom")
end

@testset "outputs writer: systems path" begin
    m = _single_meta()
    ad = simulation_axis_data(m)
    uuid, name = first(IS.get_systems(m))
    vals = merge(_all_values(m), Dict(("model", _NAME) => rand(48, 76, 7)))
    tbls = _all_tables(m)
    dir = mktempdir()
    IS.write_outputs(dir, m; axis_data = ad, values = vals, tables = tbls,
        systems = Dict(uuid => _MockSystem()))
    @test read(joinpath(dir, name, "marker.txt"), String) == "x"

    # a failing bundle writer: original error surfaces, run marked FAILED, file closed
    dir = mktempdir()
    @test_throws "bundle boom" IS.write_outputs(dir, m; axis_data = ad, values = vals,
        tables = tbls, systems = Dict(uuid => _FailingSystem()))
    @test IS.get_status(IS.read_outputs_document(joinpath(dir, "outputs.json"))) ==
          IS.Simulation.RunStatus.FAILED
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r") do f
        @test haskey(f, "/model/datasets")
    end

    # bad uuid fails before any file exists
    dir = joinpath(mktempdir(), "out")
    @test_throws ArgumentError IS.write_outputs(dir, m; axis_data = ad, values = vals,
        tables = tbls, systems = Dict("no-such-uuid" => _MockSystem()))
    @test !ispath(dir)

    # bundle directory must be a plain relative name
    for bad in ("../x", "/abs", "a/b", "..", "")
        m2 = deepcopy(m)
        m2.systems[uuid] = bad
        dir = joinpath(mktempdir(), "out")
        @test_throws InfrastructureOutputSchemas.SchemaValidationError IS.write_outputs(
            dir, m2; axis_data = ad,
            values = vals, tables = tbls, systems = Dict(uuid => _MockSystem()))
        @test !ispath(dir)
    end
end

@testset "outputs writer: appended values are readable before finalize" begin
    m = _single_meta()
    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
    IS.write_execution!(w, "model", _NAME, fill(4.0, 48, 76), 2)
    flush(w)
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r") do f
        a = read(f["/model/datasets/FlowVariable__Compressor"])
        @test all(a[:, :, 2] .== 4.0)
    end
    IS.write_table!(w, "model", "optimizer_stats",
        (execution = collect(1:7), objective_value = fill(2.5, 7),
            termination_status = fill(1, 7), solve_time = rand(7)))
    flush(w)
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r") do f
        @test all(read(f["/model/tables/optimizer_stats/objective_value"]) .== 2.5)
    end
    IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
end

@testset "outputs writer: finalize! accepts only terminal statuses" begin
    m = _single_meta()
    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
    @test_throws ArgumentError IS.finalize!(w; status = IS.Simulation.RunStatus.RUNNING)
    @test_throws ArgumentError IS.finalize!(
        w; status = IS.Simulation.RunStatus.INITIALIZED)
    @test w.document.status == IS.Simulation.RunStatus.RUNNING
    for ((model, name), v) in _all_values(m)
        IS.write_values!(w, model, name, v)
    end
    for ((model, name), cols) in _all_tables(m)
        IS.write_table!(w, model, name, cols)
    end
    for name in values(IS.get_systems(m))
        mkpath(joinpath(dir, name))
    end
    IS.finalize!(w; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
    @test IS.get_status(IS.read_outputs_document(joinpath(dir, "outputs.json"))) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "outputs writer: refuses a directory that holds outputs files" begin
    m = _single_meta()
    ad = simulation_axis_data(m)
    dir = mktempdir()
    IS.write_outputs(dir, m; axis_data = ad, values = _all_values(m),
        tables = _all_tables(m), systems = _bundle_systems(m))
    @test_throws ArgumentError IS.open_outputs_writer(dir, m; axis_data = ad)
    @test_throws joinpath(dir, "outputs.json") IS.open_outputs_writer(
        dir, m; axis_data = ad)
    @test IS.get_status(IS.read_outputs_document(joinpath(dir, "outputs.json"))) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    rm(joinpath(dir, "outputs.json"))
    @test_throws ArgumentError IS.open_outputs_writer(dir, m; axis_data = ad)
    @test_throws joinpath(dir, "outputs.h5") IS.open_outputs_writer(
        dir, m; axis_data = ad)
    @test_throws ArgumentError IS.write_outputs(
        dir, m; axis_data = ad, values = Dict{Tuple{String, String}, Any}(), tables = Dict(),
    )
end

@testset "outputs writer: a failed JSON write leaves the writer finalizable" begin
    m = _single_meta()
    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
    for ((model, name), v) in _all_values(m)
        IS.write_values!(w, model, name, v)
    end
    for ((model, name), cols) in _all_tables(m)
        IS.write_table!(w, model, name, cols)
    end
    for name in values(IS.get_systems(m))
        mkpath(joinpath(dir, name))
    end
    json = joinpath(dir, "outputs.json")
    if !Sys.iswindows() && !iszero(Libc.getuid())
        before = read(json, String)
        inode = stat(json).inode
        # A read-only directory makes the temporary file fail.
        chmod(dir, 0o555)
        @test_throws SystemError IS.finalize!(
            w; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
        chmod(dir, 0o755)
        @test read(json, String) == before
        @test sort!(readdir(dir)) == sort!(
            ["outputs.h5", "outputs.json", collect(values(IS.get_systems(m)))...],
        )
        @test IS.get_status(IS.read_outputs_document(json)) ==
              IS.Simulation.RunStatus.RUNNING
        @test w.document.status == IS.Simulation.RunStatus.RUNNING
        @test_throws ArgumentError IS.write_execution!(
            w,
            "model",
            _NAME,
            fill(1.0, 48, 76),
            1,
        )
        IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
        @test IS.get_status(IS.read_outputs_document(json)) ==
              IS.Simulation.RunStatus.FAILED
        @test w.document.status == IS.Simulation.RunStatus.FAILED
        @test !isopen(w.file)
        # The manifest is replaced, not rewritten in place.
        @test stat(json).inode != inode
    else
        IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
        @test IS.get_status(IS.read_outputs_document(json)) ==
              IS.Simulation.RunStatus.FAILED
    end
end

@testset "outputs writer: SUCCESSFULLY_FINALIZED needs every dataset and table" begin
    m = _single_meta()
    ad = simulation_axis_data(m)
    success = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = ad)
    @test_throws ArgumentError IS.finalize!(w; status = success)
    @test_throws "never written" IS.finalize!(w; status = success)
    @test_throws "table optimizer_stats was never written" IS.finalize!(
        w; status = success)
    @test w.document.status == IS.Simulation.RunStatus.RUNNING && isopen(w.file)
    # a failed attempt leaves the writer usable
    for ((model, name), v) in _all_values(m)
        if name != _NAME
            IS.write_values!(w, model, name, v)
        end
    end
    for ((model, name), cols) in _all_tables(m)
        IS.write_table!(w, model, name, cols)
    end
    # a dataset with an execution that was never written
    for i in 1:6
        IS.write_execution!(w, "model", _NAME, fill(1.0, 48, 76), i)
    end
    @test_throws "dataset FlowVariable__Compressor lacks executions [7]" IS.finalize!(
        w; status = success)
    IS.write_execution!(w, "model", _NAME, fill(1.0, 48, 76), 7)
    @test_throws "bundle directory" IS.finalize!(w; status = success)
    @test w.document.status == IS.Simulation.RunStatus.RUNNING && isopen(w.file)
    for name in values(IS.get_systems(m))
        mkpath(joinpath(dir, name))
    end
    IS.finalize!(w; status = success)
    @test IS.get_status(IS.read_outputs_document(joinpath(dir, "outputs.json"))) ==
          IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
end

@testset "outputs writer: SUCCESSFULLY_FINALIZED refuses a document changed after open" begin
    m = _single_meta()
    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
    entry = outputs_model(m, "model")
    set_outputs_axis!(
        entry, "execution", _with(outputs_axis(entry, "execution"); count = 8),
    )
    @test_throws "the document changed after open_outputs_writer" IS.finalize!(
        w; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
    @test w.document.status == IS.Simulation.RunStatus.RUNNING && isopen(w.file)
    IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
    @test IS.read_outputs_document(joinpath(dir, "outputs.json")).status ==
          IS.Simulation.RunStatus.FAILED
end

@testset "outputs writer: FAILED is allowed at any point" begin
    m = _single_meta()
    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
    IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
    @test IS.get_status(IS.read_outputs_document(joinpath(dir, "outputs.json"))) ==
          IS.Simulation.RunStatus.FAILED
end

@testset "outputs writer: write_outputs with a missing dataset fails the run" begin
    m = _single_meta()
    dir = mktempdir()
    @test_throws "never written" IS.write_outputs(dir, m;
        axis_data = simulation_axis_data(m), values = Dict{Tuple{String, String}, Any}(),
        tables = Dict())
    @test IS.get_status(IS.read_outputs_document(joinpath(dir, "outputs.json"))) ==
          IS.Simulation.RunStatus.FAILED
end

@testset "outputs writer: abort! marks FAILED and closes the file" begin
    m = _single_meta()
    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
    @test IS.abort!(w) === nothing
    @test !isopen(w.file)
    @test IS.get_status(IS.read_outputs_document(joinpath(dir, "outputs.json"))) ==
          IS.Simulation.RunStatus.FAILED
end

@testset "outputs writer: write_attachment! writes a group that finalize! accepts" begin
    m = _single_meta_with_attachment()
    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
    _write_all_but_attachments!(w, m, dir)
    IS.write_attachment!(_write_marker!, w, "model", "factors")
    IS.finalize!(w; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r") do f
        @test read(f["/model/attachments/factors/marker"]) == Int64[1, 2, 3]
        @test read(HDF5.attributes(f["/model/attachments/factors"])["format_version"]) == 1
    end
end

@testset "outputs writer: SUCCESSFULLY_FINALIZED needs every attachment" begin
    m = _single_meta_with_attachment()
    success = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED
    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
    _write_all_but_attachments!(w, m, dir)
    @test_throws "model model: attachment factors was never written" IS.finalize!(
        w; status = success)
    @test w.document.status == IS.Simulation.RunStatus.RUNNING && isopen(w.file)
    IS.write_attachment!(_write_marker!, w, "model", "factors")
    IS.finalize!(w; status = success)
    @test IS.get_status(IS.read_outputs_document(joinpath(dir, "outputs.json"))) == success
end

@testset "outputs writer: write_attachment! refuses undeclared, repeated, and late writes" begin
    m = _single_meta_with_attachment()
    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
    @test_throws "model model: no attachment nope" IS.write_attachment!(
        _write_marker!, w, "model", "nope")
    @test_throws "unknown model nope" IS.write_attachment!(
        _write_marker!, w, "nope", "factors")
    IS.write_attachment!(_write_marker!, w, "model", "factors")
    @test_throws "model model: attachment factors is already written" IS.write_attachment!(
        _write_marker!, w, "model", "factors")
    IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
    @test_throws "is not running" IS.write_attachment!(
        _write_marker!,
        w,
        "model",
        "factors",
    )
end

@testset "outputs writer: a failure inside the attachment producer fails the run" begin
    m = _single_meta_with_attachment()
    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
    _write_all_but_attachments!(w, m, dir)
    @test_throws "attachment producer failed" IS.write_attachment!(
        _fail_inside, w, "model", "factors")
    @test_throws "attachment factors was never written" IS.finalize!(
        w; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
    IS.abort!(w)
    @test !isopen(w.file)
    @test IS.get_status(IS.read_outputs_document(joinpath(dir, "outputs.json"))) ==
          IS.Simulation.RunStatus.FAILED
end

@testset "outputs writer: write_outputs rejects a declared attachment before any write" begin
    m = _single_meta_with_attachment()
    dir = joinpath(mktempdir(), "out")
    @test_throws "model model: attachment factors cannot be written by write_outputs" IS.write_outputs(
        dir, m; axis_data = simulation_axis_data(m), values = _all_values(m),
        tables = _all_tables(m), systems = _bundle_systems(m))
    @test !ispath(dir)
end

@testset "outputs writer: write_attachment! closes the group after a failed producer" begin
    m = _single_meta_with_attachment()
    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
    _write_all_but_attachments!(w, m, dir)
    group = Ref{HDF5.Group}()
    function _capture!(g::HDF5.Group)
        group[] = g
        error("attachment producer failed")
    end
    @test_throws "attachment producer failed" IS.write_attachment!(
        _capture!, w, "model", "factors")
    @test !isvalid(group[])
    IS.abort!(w)
end

@testset "outputs convention check" begin
    m = _single_meta()
    axis_data = simulation_axis_data(m)
    seen = Ref{Any}(nothing)
    function _record(json)
        seen[] = json
        return
    end
    _reject(json) = error("convention check failed")

    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = axis_data, check = _record)
    @test seen[] isa Dict{String, Any}
    @test seen[]["models"][1]["name"] == "model"
    IS.abort!(w)

    bad = joinpath(mktempdir(), "out")
    @test_throws "convention check failed" IS.open_outputs_writer(
        bad, m; axis_data = axis_data, check = _reject)
    @test !ispath(bad)
    @test_throws "convention check failed" IS.write_outputs(
        bad, m; axis_data = axis_data, values = _all_values(m),
        tables = _all_tables(m), systems = _bundle_systems(m), check = _reject)
    @test !ispath(bad)

    ok = mktempdir()
    IS.write_outputs(ok, m; axis_data = axis_data, values = _all_values(m),
        tables = _all_tables(m), systems = _bundle_systems(m))
    @test IS.get_document(IS.open_outputs_reader(ok)) isa IS.OutputsDocument
    @test IS.get_document(IS.open_outputs_reader(ok; check = _record)) isa
          IS.OutputsDocument
    @test_throws "convention check failed" IS.open_outputs_reader(ok; check = _reject)
end

@testset "outputs writer: write_attachment! retries after a failed producer" begin
    m = _single_meta_with_attachment()
    dir = mktempdir()
    w = IS.open_outputs_writer(dir, m; axis_data = simulation_axis_data(m))
    _write_all_but_attachments!(w, m, dir)
    function _partial!(g::HDF5.Group)
        g["leftover"] = Int64[9]
        error("attachment producer failed")
    end
    @test_throws "attachment producer failed" IS.write_attachment!(
        _partial!, w, "model", "factors")
    IS.write_attachment!(_write_marker!, w, "model", "factors")
    IS.finalize!(w; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
    HDF5.h5open(joinpath(dir, "outputs.h5"), "r") do f
        @test read(f["/model/attachments/factors/marker"]) == Int64[1, 2, 3]
        @test !haskey(f, "/model/attachments/factors/leftover")
    end
end
