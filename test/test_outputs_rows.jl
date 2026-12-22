# Tests rows of a time status axis: the chunk buffer and the ascending rule.

const _EM = "Emulate"
const _FLOW = "FlowVariable__Pipe"

@testset "outputs rows: rows reach HDF5 one whole chunk at a time" begin
    w = _open_emulator(mktempdir())
    @test isnothing(IS.write_rows!(w, _EM, _FLOW, _row_values(1:3), 1:3))
    flush(w)
    @test _stored_status(w, _EM, _FLOW) == fill(_UNWRITTEN, 12)
    IS.write_rows!(w, _EM, _FLOW, _row_values(4:6), 4:6)
    flush(w)
    @test _stored_status(w, _EM, _FLOW) == [fill(_WRITTEN, 4); fill(_UNWRITTEN, 8)]
    @test _stored_values(w, _EM, _FLOW)[:, 1:4] == _row_values(1:4)
    @test all(isnan, _stored_values(w, _EM, _FLOW)[:, 5:12])
    IS.write_rows!(w, _EM, _FLOW, _row_values(7:12), 7:12)
    flush(w)
    @test _stored_status(w, _EM, _FLOW) == fill(_WRITTEN, 12)
    @test _stored_values(w, _EM, _FLOW) == _row_values(1:12)
    IS.abort!(w)
end

@testset "outputs rows: a gap inside a chunk stays UNWRITTEN with the fill value" begin
    w = _open_emulator(mktempdir())
    IS.write_rows!(w, _EM, _FLOW, _row_values(1:2), 1:2)
    IS.write_rows!(w, _EM, _FLOW, _row_values(4:4), 4:4)
    flush(w)
    @test _stored_status(w, _EM, _FLOW) ==
          [_WRITTEN, _WRITTEN, _UNWRITTEN, _WRITTEN, fill(_UNWRITTEN, 8)...]
    stored = _stored_values(w, _EM, _FLOW)
    @test stored[:, [1, 2, 4]] == _row_values([1, 2, 4])
    @test all(isnan, stored[:, 3])
    IS.abort!(w)
end

@testset "outputs rows: finalize! writes the buffered rows" begin
    dir = mktempdir()
    doc = _emulator_doc()
    w = _open_emulator(dir, doc)
    IS.write_rows!(w, _EM, _FLOW, _row_values(1:6), 1:6)
    _bundles!(doc, dir)
    IS.finalize!(w; status = IS.Simulation.RunStatus.FAILED)
    r = IS.open_outputs_reader(dir)
    @test IS.read_part_status(r, _EM, _FLOW) == [fill(_WRITTEN, 6); fill(_UNWRITTEN, 6)]
    @test IS.read_dataset(r, _EM, _FLOW; require_written = false)[1][:, 1:6] ==
          _row_values(1:6)
end

@testset "outputs rows: row writes are ascending, in range, and on a time status axis" begin
    w = _open_emulator(mktempdir(), _emulator_doc(; static = true))
    IS.write_rows!(w, _EM, _FLOW, _row_values(1:6), 1:6)
    @test_throws "model Emulate: dataset FlowVariable__Pipe rows 5:6 are not after the rows already written or skipped (next free row 7)" IS.write_rows!(
        w,
        _EM,
        _FLOW,
        _row_values(5:6),
        5:6,
    )
    @test_throws "model Emulate: dataset FlowVariable__Pipe rows 12:13 are outside 1:12" IS.write_rows!(
        w,
        _EM,
        _FLOW,
        _row_values(12:13),
        12:13,
    )
    @test_throws ArgumentError IS.write_rows!(w, _EM, _FLOW, _row_values(7:8), 7:9)
    @test_throws "model Emulate: dataset Static__Pipe has no time status axis" IS.write_rows!(
        w,
        _EM,
        "Static__Pipe",
        zeros(3, 1),
        1:1,
    )
    @test_throws "model Emulate: dataset FlowVariable__Pipe has SKIPPED positions or rows waiting in the row buffer; write_values! cannot overwrite them" IS.write_values!(
        w,
        _EM,
        _FLOW,
        _row_values(1:12),
    )
    IS.abort!(w)
    w = _open_single(mktempdir())
    @test_throws "model model: dataset FlowVariable__Compressor has no time status axis" IS.write_rows!(
        w,
        "model",
        _NAME,
        zeros(48, 76, 1),
        1:1,
    )
    IS.abort!(w)
end

@testset "outputs rows: a write in a later chunk sends the open chunk to HDF5" begin
    w = _open_emulator(mktempdir())
    IS.write_rows!(w, _EM, _FLOW, _row_values(2:3), 2:3)
    IS.write_rows!(w, _EM, _FLOW, _row_values(9:9), 9:9)
    flush(w)
    @test _stored_status(w, _EM, _FLOW) ==
          [_UNWRITTEN, _WRITTEN, _WRITTEN, fill(_UNWRITTEN, 9)...]
    @test _stored_values(w, _EM, _FLOW)[:, 2:3] == _row_values(2:3)
    IS.abort!(w)
end

@testset "outputs rows: no row is free after write_values!" begin
    w = _open_emulator(mktempdir())
    IS.write_rows!(w, _EM, _FLOW, _row_values(1:4), 1:4)
    IS.write_values!(w, _EM, _FLOW, _row_values(1:12))
    @test_throws "rows 5:5 are not after the rows already written or skipped (next free row 13)" IS.write_rows!(
        w, _EM, _FLOW, _row_values(5:5), 5:5)
    IS.abort!(w)
end
