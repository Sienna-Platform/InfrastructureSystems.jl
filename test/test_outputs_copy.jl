# Tests copy_outputs_range!.

const _COPY_T0 = Dates.DateTime(2024, 1, 1)

# A source artifact of `n` rows starting `offset` rows after _COPY_T0, rows 1:2 and 4:n
# written with 100 + row, row 3 skipped, and every stats row written. `change!` edits the
# source model before the artifact opens.
function _copy_source(;
    offset = 4,
    n = 6,
    labels = ["p1" "p2" "p3"],
    resolution = Dates.Minute(5),
    change! = identity,
)
    dir = mktempdir()
    doc = _emulator_doc(;
        initial = _COPY_T0 + resolution * offset,
        n = n,
        resolution = resolution,
    )
    change!(outputs_model(doc, "Emulate"))
    w = IS.open_outputs_writer(dir, doc; axis_data = _emulator_axis_data(labels))
    IS.write_rows!(w, "Emulate", "FlowVariable__Pipe", _row_values(101:102), 1:2)
    IS.mark_skipped!(w, "Emulate", 3:3)
    IS.write_rows!(w, "Emulate", "FlowVariable__Pipe", _row_values(104:(100 + n)), 4:n)
    IS.write_table!(
        w,
        "Emulate",
        "optimizer_stats",
        (solve_time = collect(101.0:(100.0 + n)),),
    )
    _bundles!(doc, dir)
    IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
    return IS.open_outputs_reader(dir)
end

@testset "outputs copy: rows copy at an offset, skips stay skipped" begin
    source = _copy_source()
    dir = mktempdir()
    doc = _emulator_doc()
    w = _open_emulator(dir, doc)
    IS.write_rows!(w, "Emulate", "FlowVariable__Pipe", _row_values(1:4), 1:4)
    @test isnothing(
        IS.copy_outputs_range!(w, source, "Emulate", 1:6, 5; tables = ["optimizer_stats"]),
    )
    IS.write_rows!(w, "Emulate", "FlowVariable__Pipe", _row_values(11:12), 11:12)
    IS.write_table_rows!(
        w,
        "Emulate",
        "optimizer_stats",
        (solve_time = [1.0, 2.0, 3.0, 4.0],),
        1:4,
    )
    IS.write_table_rows!(
        w,
        "Emulate",
        "optimizer_stats",
        (solve_time = [11.0, 12.0],),
        11:12,
    )
    _bundles!(doc, dir)
    IS.finalize!(w; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
    r = IS.open_outputs_reader(dir)
    @test IS.read_part_status(r, "Emulate", "FlowVariable__Pipe") ==
          [fill(_WRITTEN, 6); _SKIPPED; fill(_WRITTEN, 5)]
    values, _ = IS.read_dataset(r, "Emulate", "FlowVariable__Pipe"; require_written = false)
    @test values[:, [1:6; 8:12]] ==
          _row_values([1, 2, 3, 4, 101, 102, 104, 105, 106, 11, 12])
    @test all(isnan, values[:, 7])
    @test IS.read_table(r, "Emulate", "optimizer_stats").solve_time ==
          [1.0, 2.0, 3.0, 4.0, 101.0, 102.0, 103.0, 104.0, 105.0, 106.0, 11.0, 12.0]
end

@testset "outputs copy: executions copy into a decision model at an offset" begin
    m = _single_meta()
    src_meta = _single_meta()
    entry = outputs_model(src_meta, "model")
    execution = outputs_axis(entry, "execution")
    set_outputs_axis!(
        entry,
        "execution",
        _with(execution;
            initial_timestamp = execution.initial_timestamp + execution.interval * 2,
            count = 3),
    )
    entry.tables[1] = _with(entry.tables[1]; length = 3)
    src_dir = mktempdir()
    sw = _open_single(src_dir, src_meta)
    for e in 1:3
        _write_single_execution!(sw, src_meta, e)
    end
    _bundles!(src_meta, src_dir)
    IS.finalize!(sw; status = IS.Simulation.RunStatus.FAILED)
    w = _open_single(mktempdir(), m)
    IS.copy_outputs_range!(w, IS.open_outputs_reader(src_dir), "model", 1:3, 3)
    flush(w)
    @test _stored_status(w, "model", _NAME) ==
          [_UNWRITTEN, _UNWRITTEN, _WRITTEN, _WRITTEN, _WRITTEN, _UNWRITTEN, _UNWRITTEN]
    @test _stored_values(w, "model", _NAME)[:, :, 3] == fill(1.0, 48, 76)
    @test _stored_values(w, "model", _NAME)[:, :, 5] == fill(3.0, 48, 76)
    IS.abort!(w)
end

@testset "outputs copy: timestamps, steps, and axis data must agree" begin
    w = _open_emulator(mktempdir())
    @test_throws "model Emulate: source position 1 has timestamp 2024-01-01T00:20:00, destination position 4 has timestamp 2024-01-01T00:15:00" IS.copy_outputs_range!(
        w,
        _copy_source(),
        "Emulate",
        1:6,
        4,
    )
    @test_throws r"model Emulate: run axis \"time\" has step .* in the source and .* in the destination" IS.copy_outputs_range!(
        w,
        _copy_source(; offset = 2, resolution = Dates.Minute(10)),
        "Emulate",
        1:6,
        5,
    )
    @test_throws "model Emulate: axis \"Pipe\" differs between the source and the destination" IS.copy_outputs_range!(
        w,
        _copy_source(; labels = ["p1" "p2" "x"]),
        "Emulate",
        1:6,
        5,
    )
    flush(w)
    @test _stored_status(w, "Emulate", "FlowVariable__Pipe") == fill(_UNWRITTEN, 12)
    IS.abort!(w)
end

@testset "outputs copy: units must agree" begin
    w = _open_emulator(mktempdir())
    dataset_units = _copy_source(;
        change! = m -> m.datasets[1] = _with(m.datasets[1]; units = "ft3/s"),
    )
    @test_throws "model Emulate: dataset FlowVariable__Pipe differs between the source and the destination" IS.copy_outputs_range!(
        w,
        dataset_units,
        "Emulate",
        1:6,
        5,
    )
    column_units = _copy_source(;
        change! = m ->
            m.tables[1] = _with(
                m.tables[1];
                columns = [IS.OutputColumn("solve_time", "f64", "Time", IS.NU, "s")],
            ),
    )
    @test_throws "model Emulate: table optimizer_stats differs between the source and the destination" IS.copy_outputs_range!(
        w,
        column_units,
        "Emulate",
        1:6,
        5;
        tables = ["optimizer_stats"],
    )
    flush(w)
    @test _stored_status(w, "Emulate", "FlowVariable__Pipe") == fill(_UNWRITTEN, 12)
    IS.abort!(w)
end

@testset "outputs copy: nothing is written when a check fails" begin
    source = _copy_source()
    w = _open_emulator(mktempdir())
    IS.write_rows!(w, "Emulate", "FlowVariable__Pipe", _row_values(1:6), 1:6)
    @test_throws "rows 5:10 are not after the rows already written or skipped (next free row 7)" IS.copy_outputs_range!(
        w,
        source,
        "Emulate",
        1:6,
        5,
    )
    IS.abort!(w)
    unwritten_dir = mktempdir()
    doc = _emulator_doc(; initial = _COPY_T0 + Dates.Minute(20), n = 6)
    uw = IS.open_outputs_writer(unwritten_dir, doc; axis_data = _emulator_axis_data())
    IS.write_rows!(uw, "Emulate", "FlowVariable__Pipe", _row_values(1:2), 1:2)
    _bundles!(doc, unwritten_dir)
    IS.finalize!(uw; status = IS.Simulation.RunStatus.FAILED)
    w = _open_emulator(mktempdir())
    @test_throws "model Emulate: dataset FlowVariable__Pipe: source positions 3 (UNWRITTEN), 4 (UNWRITTEN), 5 (UNWRITTEN), 6 (UNWRITTEN) are UNWRITTEN" IS.copy_outputs_range!(
        w,
        IS.open_outputs_reader(unwritten_dir),
        "Emulate",
        1:6,
        5,
    )
    flush(w)
    @test _stored_status(w, "Emulate", "FlowVariable__Pipe") == fill(_UNWRITTEN, 12)
    IS.abort!(w)
end

@testset "outputs copy: a dataset without the run axis is named" begin
    src_dir = mktempdir()
    src_doc = _emulator_doc(; initial = _COPY_T0 + Dates.Minute(20), n = 6, static = true)
    sw = IS.open_outputs_writer(src_dir, src_doc; axis_data = _emulator_axis_data())
    _bundles!(src_doc, src_dir)
    IS.finalize!(sw; status = IS.Simulation.RunStatus.FAILED)
    w = _open_emulator(mktempdir(), _emulator_doc(; static = true))
    @test_throws "model Emulate: dataset Static__Pipe has no run axis \"time\"; copy_outputs_range! copies datasets along the run axis only" IS.copy_outputs_range!(
        w,
        IS.open_outputs_reader(src_dir),
        "Emulate",
        1:6,
        5,
    )
    IS.abort!(w)
end

@testset "outputs copy: a skipped execution and every table column type copy" begin
    m = _single_meta()
    stats = only(IS.get_tables(outputs_model(m, "model")))
    set_columns!(doc) =
        outputs_model(doc, "model").tables[1] = _with(
            stats;
            columns = [
                IS.OutputColumn("str", "str"),
                IS.OutputColumn("i64", "i64", "Time", IS.NU, "s"),
                IS.OutputColumn("bool", "bool"),
            ],
        )
    src_doc = _single_meta()
    foreach(set_columns!, (m, src_doc))
    src_dir = mktempdir()
    sw = _open_single(src_dir, src_doc)
    _write_single_execution!(sw, src_doc, 1)
    IS.mark_skipped!(sw, "model", 2:3)
    columns = (str = ["a", "b"], i64 = [3, 4], bool = [true, false])
    IS.write_table_rows!(sw, "model", stats.name, columns, 1:2)
    close(sw)
    _bundles!(src_doc, src_dir)
    source =
        @test_logs (:warn, r"RUNNING") match_mode = :any IS.open_outputs_reader(src_dir)
    dir = mktempdir()
    w = _open_single(dir, m)
    IS.copy_outputs_range!(w, source, "model", 1:2, 1; tables = [stats.name])
    @test_throws "model model: dataset $_NAME destination positions 2 (SKIPPED) are not UNWRITTEN" IS.copy_outputs_range!(
        w,
        source,
        "model",
        2:2,
        2,
    )
    @test_throws "model model: table $(stats.name) source rows 3 (UNWRITTEN) are not WRITTEN" IS.copy_outputs_range!(
        w,
        source,
        "model",
        3:3,
        3;
        tables = [stats.name],
    )
    _bundles!(m, dir)
    IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
    r = IS.open_outputs_reader(dir)
    @test IS.read_part_status(r, "model", _NAME) ==
          [_WRITTEN; _SKIPPED; fill(_UNWRITTEN, 5)]
    @test IS.read_dataset(r, "model", _NAME; execution = 1)[1] == fill(1.0, 48, 76)
    table = IS.read_table(r, "model", stats.name; require_written = false)
    @test map(v -> v[1:2], table) == columns
end

@testset "outputs copy: artifacts, ranges, datasets, and tables must fit" begin
    source = _copy_source()
    dir = mktempdir()
    w = _open_emulator(dir)
    copy_rows!(w, source, positions, start; kw...) =
        IS.copy_outputs_range!(w, source, "Emulate", positions, start; kw...)
    same = @test_logs (:warn, r"RUNNING") match_mode = :any begin
        _bundles!(_emulator_doc(), dir)
        IS.open_outputs_reader(dir)
    end
    @test_throws "source and destination are both $(realpath(dir))" copy_rows!(
        w,
        same,
        1:6,
        5,
    )
    @test_throws "model Emulate: source positions 1:7 are outside 1:6" copy_rows!(
        w,
        source,
        1:7,
        5,
    )
    @test_throws "model Emulate: destination positions 8:13 are outside 1:12" copy_rows!(
        w,
        source,
        1:6,
        8,
    )
    @test_throws "model Emulate: table nope is not in the source" copy_rows!(
        w,
        source,
        1:6,
        5;
        tables = ["nope"],
    )
    IS.abort!(w)
    w = _open_emulator(mktempdir(), _emulator_doc(; static = true))
    @test_throws "model Emulate: dataset Static__Pipe is not in the source" copy_rows!(
        w,
        source,
        1:6,
        5,
    )
    IS.abort!(w)
    w = _open_single(mktempdir())
    @test_throws "model model is not in the artifact at" IS.copy_outputs_range!(
        w, source, "model", 1:1, 1)
    IS.abort!(w)
end
