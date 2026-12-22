# Tests skipped positions, table rows, and what finalize! accepts.

@testset "outputs skip: a decision run with one skipped execution finalizes" begin
    m = _single_meta()
    dir = mktempdir()
    w = _open_single(dir, m)
    for e in (1, 2, 4, 5, 6, 7)
        _write_single_execution!(w, m, e)
    end
    @test isnothing(IS.mark_skipped!(w, "model", 3:3))
    IS.write_table!(
        w,
        "model",
        "optimizer_stats",
        _all_tables(m)[("model", "optimizer_stats")],
    )
    _bundles!(m, dir)
    IS.finalize!(w; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
    r = IS.open_outputs_reader(dir)
    @test IS.read_part_status(r, "model", _NAME) ==
          [_WRITTEN, _WRITTEN, _SKIPPED, _WRITTEN, _WRITTEN, _WRITTEN, _WRITTEN]
    @test_throws "positions 3 (SKIPPED) are not WRITTEN" IS.read_dataset(r, "model", _NAME)
    values, _ = IS.read_dataset(r, "model", _NAME; require_written = false)
    @test all(isnan, values[:, :, 3])
    @test values[:, :, 2] == fill(2.0, 48, 76)
    @test all(
        isnan,
        IS.read_dataset(r, "model", _NAME; execution = 3, require_written = false)[1],
    )
    @test IS.read_table_status(r, "model", "optimizer_stats") == fill(_WRITTEN, 7)
end

@testset "outputs skip: emulator rows cross chunk boundaries with a skip in the middle" begin
    dir = mktempdir()
    doc = _emulator_doc()
    w = _open_emulator(dir, doc)
    IS.write_rows!(w, "Emulate", "FlowVariable__Pipe", _row_values(1:3), 1:3)
    IS.mark_skipped!(w, "Emulate", 4:6)
    flush(w)
    @test _stored_status(w, "Emulate", "FlowVariable__Pipe") ==
          [fill(_WRITTEN, 3); _SKIPPED; fill(_UNWRITTEN, 8)]
    IS.write_rows!(w, "Emulate", "FlowVariable__Pipe", _row_values(7:12), 7:12)
    IS.write_table!(w, "Emulate", "optimizer_stats", (solve_time = collect(1.0:12.0),))
    _bundles!(doc, dir)
    IS.finalize!(w; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
    r = IS.open_outputs_reader(dir)
    @test IS.read_part_status(r, "Emulate", "FlowVariable__Pipe") ==
          [fill(_WRITTEN, 3); fill(_SKIPPED, 3); fill(_WRITTEN, 6)]
    @test_throws "positions 4 (SKIPPED), 5 (SKIPPED), 6 (SKIPPED) are not WRITTEN" IS.read_dataset(
        r,
        "Emulate",
        "FlowVariable__Pipe",
    )
    values, names =
        IS.read_dataset(r, "Emulate", "FlowVariable__Pipe"; require_written = false)
    @test values[:, [1:3; 7:12]] == _row_values([1:3; 7:12])
    @test all(isnan, values[:, 4:6])
    @test names == ["Pipe", "time"]
end

@testset "outputs skip: mark_skipped! takes unwritten positions in range" begin
    m = _single_meta()
    w = _open_single(mktempdir(), m)
    _write_single_execution!(w, m, 2)
    @test_throws r"model model: dataset \w+ positions 2 \(WRITTEN\) are not UNWRITTEN; mark_skipped! takes UNWRITTEN positions only" IS.mark_skipped!(
        w,
        "model",
        2:2,
    )
    IS.mark_skipped!(w, "model", 5:5)
    @test_throws r"positions 5 \(SKIPPED\) are not UNWRITTEN" IS.mark_skipped!(
        w,
        "model",
        5:5,
    )
    @test_throws "model model: positions 8:8 are outside 1:7" IS.mark_skipped!(
        w,
        "model",
        8:8,
    )
    @test_throws "model model: dataset FlowVariable__Compressor execution 5 is SKIPPED" IS.write_execution!(
        w,
        "model",
        _NAME,
        zeros(48, 76),
        5,
    )
    @test_throws "has SKIPPED positions or rows waiting in the row buffer" IS.write_values!(
        w,
        "model",
        _NAME,
        zeros(48, 76, 7),
    )
    IS.abort!(w)
    w = _open_emulator(mktempdir())
    IS.write_rows!(w, "Emulate", "FlowVariable__Pipe", _row_values(1:6), 1:6)
    @test_throws "model Emulate: dataset FlowVariable__Pipe rows 6:6 are not after the rows already written or skipped (next free row 7)" IS.mark_skipped!(
        w,
        "Emulate",
        6:6,
    )
    IS.abort!(w)
end

@testset "outputs skip: table rows are written directly and finalize! requires each row" begin
    m = _single_meta()
    dir = mktempdir()
    w = _open_single(dir, m)
    for ((model, name), v) in _all_values(m)
        IS.write_values!(w, model, name, v)
    end
    @test isnothing(
        IS.write_table_rows!(
            w,
            "model",
            "optimizer_stats",
            _table_rows(m, "model", "optimizer_stats", 1:3),
            1:3,
        ),
    )
    IS.write_table_rows!(
        w,
        "model",
        "optimizer_stats",
        _table_rows(m, "model", "optimizer_stats", 5:7),
        5:7,
    )
    flush(w)
    @test _stored_table_status(w, "model", "optimizer_stats") ==
          [_WRITTEN, _WRITTEN, _WRITTEN, _UNWRITTEN, _WRITTEN, _WRITTEN, _WRITTEN]
    _bundles!(m, dir)
    @test_throws "model model: table optimizer_stats lacks rows [4]" IS.finalize!(
        w;
        status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED,
    )
    @test_throws "model model: table optimizer_stats rows 8:8 are outside 1:7" IS.write_table_rows!(
        w,
        "model",
        "optimizer_stats",
        _table_rows(m, "model", "optimizer_stats", 8:8),
        8:8,
    )
    @test_throws "has length 1, expected 2" IS.write_table_rows!(
        w,
        "model",
        "optimizer_stats",
        _table_rows(m, "model", "optimizer_stats", 4:4),
        4:5,
    )
    @test_throws "differ from the document" IS.write_table_rows!(
        w,
        "model",
        "optimizer_stats",
        (nope = [1.0],),
        4:4,
    )
    IS.write_table_rows!(
        w,
        "model",
        "optimizer_stats",
        _table_rows(m, "model", "optimizer_stats", 4:4),
        4:4,
    )
    IS.finalize!(w; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
    stats = IS.read_table(IS.open_outputs_reader(dir), "model", "optimizer_stats")
    @test all(c -> length(c) == 7, stats)
end

@testset "outputs skip: a zero-length table and a partly written time dataset" begin
    dir = mktempdir()
    doc = _emulator_doc(; static = true, empty_table = true)
    w = _open_emulator(dir, doc)
    @test _stored_table_status(w, "Emulate", "events") == IS.PartStatus.Value[]
    IS.write_rows!(w, "Emulate", "FlowVariable__Pipe", _row_values(1:6), 1:6)
    IS.write_table!(w, "Emulate", "optimizer_stats", (solve_time = collect(1.0:12.0),))
    _bundles!(doc, dir)
    @test_throws "model Emulate: dataset FlowVariable__Pipe lacks rows [7, 8, 9, 10, 11] and 1 more" IS.finalize!(
        w;
        status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED,
    )
    @test_throws "model Emulate: dataset Static__Pipe was never written" IS.finalize!(
        w;
        status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED,
    )
    IS.write_rows!(w, "Emulate", "FlowVariable__Pipe", _row_values(7:12), 7:12)
    IS.write_values!(w, "Emulate", "Static__Pipe", [1.0, 2.0, 3.0])
    IS.finalize!(w; status = IS.Simulation.RunStatus.SUCCESSFULLY_FINALIZED)
    r = IS.open_outputs_reader(dir)
    @test IS.read_table_status(r, "Emulate", "events") == IS.PartStatus.Value[]
    @test isempty(IS.read_table(r, "Emulate", "events").value)
end

@testset "outputs skip: mark_skipped! changes nothing when one dataset fails a check" begin
    m = _single_meta()
    w = _open_single(mktempdir(), m)
    last_name = IS.get_name(last(outputs_model(m, "model").datasets))
    values = _all_values(m)[("model", last_name)]
    IS.write_execution!(
        w,
        "model",
        last_name,
        collect(selectdim(values, ndims(values), 2)),
        2,
    )
    @test_throws "dataset $last_name positions 2 (WRITTEN)" IS.mark_skipped!(
        w,
        "model",
        1:3,
    )
    flush(w)
    @test _stored_status(w, "model", _NAME) == fill(_UNWRITTEN, 7)
    IS.abort!(w)
end

@testset "outputs skip: table rows of a str column keep the other rows" begin
    m = _with_extras(_single_meta())
    w = _open_single(mktempdir(), m)
    IS.write_table_rows!(
        w,
        "model",
        "notes",
        (execution = [2, 3], note = ["bb", "ccc"]),
        2:3,
    )
    IS.write_table_rows!(w, "model", "notes", (execution = [2], note = ["b"]), 2:2)
    @test read(w.file["/model/tables/notes/note"]) == ["", "b", "ccc"]
    flush(w)
    @test _stored_table_status(w, "model", "notes") == [_UNWRITTEN, _WRITTEN, _WRITTEN]
    IS.abort!(w)
end

@testset "outputs skip: write_table! takes empty columns for a zero-length table" begin
    w = _open_emulator(mktempdir(), _emulator_doc(; empty_table = true))
    @test isnothing(IS.write_table!(w, "Emulate", "events", (value = Float64[],)))
    IS.abort!(w)
end
