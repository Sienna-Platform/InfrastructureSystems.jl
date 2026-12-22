# The axis and axis data types define no `==`, so compare them field by field.
function _same_fields(a::T, b::T) where {T}
    return all(i -> isequal(getfield(a, i), getfield(b, i)), 1:fieldcount(T))
end

_same_fields(a, b) = false

function _check_two_artifacts(w::OutputsWriter, source::OutputsReader)
    dir = realpath(w.dir)
    if realpath(get_directory(source)) == dir
        throw(
            ArgumentError(
                "copy_outputs_range! copies between two artifacts; source and destination are both $dir",
            ),
        )
    end
    return
end

_run_axis_step(axis::TimeAxis) = get_resolution(axis)
_run_axis_step(axis::ExecutionAxis) = get_interval(axis)

function _check_run_axes(model_name::AbstractString, src::OutputAxis, dst::OutputAxis)
    throw(
        ArgumentError(
            "model $model_name: run axis \"$(axis_name(src))\" is $(nameof(typeof(src))) in the source and $(nameof(typeof(dst))) in the destination",
        ),
    )
end

function _check_run_axes(
    model_name::AbstractString,
    src::T,
    dst::T,
) where {T <: Union{TimeAxis, ExecutionAxis}}
    src_step = _run_axis_step(src)
    dst_step = _run_axis_step(dst)
    if src_step != dst_step
        throw(
            ArgumentError(
                "model $model_name: run axis \"$(axis_name(src))\" has step $src_step in the source and $dst_step in the destination",
            ),
        )
    end
    return
end

function _check_run_timestamps(
    model_name::AbstractString,
    src_axis::OutputAxis,
    dst_axis::OutputAxis,
    src_positions::UnitRange{Int},
    dst_positions::UnitRange{Int},
)
    src_timestamps = axis_timestamps(src_axis)
    dst_timestamps = axis_timestamps(dst_axis)
    for (p, q) in zip(src_positions, dst_positions)
        if src_timestamps[p] != dst_timestamps[q]
            throw(
                ArgumentError(
                    "model $model_name: source position $p has timestamp $(src_timestamps[p]), destination position $q has timestamp $(dst_timestamps[q])",
                ),
            )
        end
    end
    return
end

# `what` is "axis", "dataset" or "table", with the name quoted as the errors show it.
function _throw_differs(model_name::AbstractString, what::String)
    throw(
        ArgumentError(
            "model $model_name: $what differs between the source and the destination",
        ),
    )
end

function _same_axis(
    f::HDF5.File,
    w::OutputsWriter,
    src::OutputsModel,
    dst::OutputsModel,
    name::String,
)
    if !_has_axis(src, name) || !_has_axis(dst, name)
        return false
    end
    src_axis = _find_axis(src, name)
    dst_axis = _find_axis(dst, name)
    if !_same_fields(src_axis, dst_axis)
        return false
    end
    if !takes_axis_data(dst_axis)
        return true
    end
    return _same_fields(
        _read_axis_data(f, src.name, name, src_axis),
        _read_axis_data(w.file, dst.name, name, dst_axis),
    )
end

function _check_other_axes(
    f::HDF5.File,
    w::OutputsWriter,
    src::OutputsModel,
    dst::OutputsModel,
    run_axis_name::String,
)
    names = union(axis_name.(dst.axes), axis_name.(src.axes))
    for name in names
        if name != run_axis_name && !_same_axis(f, w, src, dst, name)
            _throw_differs(dst.name, "axis \"$name\"")
        end
    end
    return
end

# `kind` is "dataset" or "table".
function _check_in_both(
    model_name::AbstractString,
    kind::String,
    name::String,
    src_names::Vector{String},
    dst_names::Vector{String},
)
    for (names, side) in ((src_names, "source"), (dst_names, "destination"))
        if !(name in names)
            throw(ArgumentError("model $model_name: $kind $name is not in the $side"))
        end
    end
    return
end

# Chunks and filters may differ: they change how HDF5 stores the values, not what they mean.
function _same_meaning(a::OutputDataset, b::OutputDataset)
    return a.axes == b.axes &&
           a.dtype == b.dtype &&
           a.entry_type == b.entry_type &&
           a.qualifiers == b.qualifiers &&
           a.quantity_kind == b.quantity_kind &&
           a.unit_system == b.unit_system &&
           a.units == b.units
end

function _check_datasets(src::OutputsModel, dst::OutputsModel, run_axis_name::String)
    src_names = get_name.(src.datasets)
    dst_names = get_name.(dst.datasets)
    for name in union(dst_names, src_names)
        _check_in_both(dst.name, "dataset", name, src_names, dst_names)
        a = _find_dataset(src, name)
        b = _find_dataset(dst, name)
        if !_same_meaning(a, b)
            _throw_differs(dst.name, "dataset $name")
        end
    end
    for dataset in dst.datasets
        if dataset.status_axis != run_axis_name
            throw(
                ArgumentError(
                    "model $(dst.name): dataset $(dataset.name) has no run axis \"$run_axis_name\"; copy_outputs_range! copies datasets along the run axis only",
                ),
            )
        end
    end
    return
end

# Throw when `accepts` is false for the status of one of `positions`. `what` starts the error
# and `rule` ends it.
function _check_statuses(
    accepts::F,
    statuses::Vector{PartStatus.Value},
    positions::UnitRange{Int},
    what::String,
    rule::String,
) where {F <: Function}
    refused = filter(p -> !accepts(statuses[p]), positions)
    if !isempty(refused)
        listing = _status_listing(refused, statuses[refused])
        throw(ArgumentError("$what $listing are $rule"))
    end
    return
end

function _check_destination(
    ::OutputsWriter,
    record::DatasetRecord{_ExecutionStatus},
    model_name::String,
    dataset_name::String,
    positions::UnitRange{Int},
)
    _check_statuses(
        ==(PartStatus.UNWRITTEN),
        PartStatus.Value.(record.status.codes),
        positions,
        "model $model_name: dataset $dataset_name destination positions",
        "not UNWRITTEN",
    )
    return
end

function _check_destination(
    w::OutputsWriter,
    record::DatasetRecord{_TimeStatus},
    model_name::String,
    dataset_name::String,
    positions::UnitRange{Int},
)
    _check_skip(w, record, model_name, dataset_name, positions)
    return
end

_same_column(a::OutputColumn, b::OutputColumn) =
    a.name == b.name && a.dtype == b.dtype && _same_fields(a.unit_info, b.unit_info)

# Columns are written by name, so their order may differ.
function _same_columns(a::OutputTable, b::OutputTable)
    return length(a.columns) == length(b.columns) &&
           all(splat(_same_column),
        zip(sort(a.columns; by = get_name), sort(b.columns; by = get_name)))
end

function _check_table(
    f::HDF5.File,
    w::OutputsWriter,
    source::OutputsReader,
    model_name::String,
    name::String,
    src_rows::UnitRange{Int},
    dst_rows::UnitRange{Int},
)
    _check_in_both(
        model_name, "table", name, list_tables(source, model_name),
        get_name.(get_tables(_find_model(w.document, model_name))),
    )
    src_table = _find_table(source.document, model_name, name)
    dst_table = _find_table(w.document, model_name, name)
    if !_same_columns(src_table, dst_table)
        _throw_differs(model_name, "table $name")
    end
    where_ = "model $model_name: table $name"
    _check_range("$where_ source rows", src_rows, src_table.length)
    _check_range("$where_ destination rows", dst_rows, dst_table.length)
    _check_statuses(
        ==(PartStatus.WRITTEN),
        _read_status(f, model_name, src_table),
        src_rows,
        "$where_ source rows",
        "not WRITTEN",
    )
    return
end

# Split `positions` into the longest runs of equal status.
function _status_runs(statuses::Vector{PartStatus.Value}, positions::UnitRange{Int})
    runs = UnitRange{Int}[]
    run_first = first(positions)
    for p in positions
        if p == last(positions) || statuses[p + 1] != statuses[p]
            push!(runs, run_first:p)
            run_first = p + 1
        end
    end
    return runs
end

function _write_copied!(
    ::OutputsWriter,
    record::DatasetRecord{_ExecutionStatus},
    ::String,
    ::String,
    values::AbstractArray,
    positions::UnitRange{Int},
)
    record.h5_dataset[_status_index(record, positions)...] = values
    _set_status!(record.status, positions, PartStatus.WRITTEN)
    return
end

function _write_copied!(
    w::OutputsWriter,
    record::DatasetRecord{_TimeStatus},
    model_name::String,
    dataset_name::String,
    values::AbstractArray,
    positions::UnitRange{Int},
)
    buffer = _row_buffer(w, (model_name, dataset_name), record)
    _buffer!(record, buffer, positions, values)
    return
end

# The checks leave only `WRITTEN` and `SKIPPED` source positions.
function _copy_dataset!(
    w::OutputsWriter,
    f::HDF5.File,
    model_name::String,
    dataset::OutputDataset,
    statuses::Vector{PartStatus.Value},
    source_positions::UnitRange{Int},
    offset::Int,
)
    record = _record(w, model_name, dataset.name)
    h5_source = f[dataset_path(model_name, dataset)]
    for run in _status_runs(statuses, source_positions)
        destination = run .+ offset
        if statuses[first(run)] == PartStatus.SKIPPED
            _skip!(w, record, model_name, dataset.name, destination)
        else
            values = h5_source[_status_index(record, run)...]
            _write_copied!(w, record, model_name, dataset.name, values, destination)
        end
    end
    return
end

function _copy_table!(
    w::OutputsWriter,
    f::HDF5.File,
    model_name::String,
    table::OutputTable,
    src_rows::UnitRange{Int},
    dst_rows::UnitRange{Int},
)
    group = f[table_group(model_name, table)]
    columns = NamedTuple{Tuple(Symbol(column.name) for column in table.columns)}(
        Tuple(group[column.name][src_rows] for column in table.columns),
    )
    write_table_rows!(w, model_name, table.name, columns, dst_rows)
    return
end

"""
    copy_outputs_range!(w, source, model_name, source_positions, destination_start; tables)

Copy `source_positions` of every dataset of the model `model_name` from the artifact of
`source` to the positions of `w` that start at `destination_start`. A position is an index on
the run axis of the model: its execution axis, or its time axis when it has no execution axis.
`WRITTEN` positions are copied, and `SKIPPED` positions are marked `SKIPPED`. On a time axis,
the copied rows follow the buffering of [`write_rows!`](@ref). `tables` names the tables whose
rows `source_positions` are copied to the same destination range; those rows may overwrite
earlier ones.

Throw `ArgumentError`, before any write, when:

  - `source` and `w` are the same artifact, or one of them has no model `model_name`;
  - the run axes differ in type or in resolution or interval, a range is empty or outside its
    run axis, or the timestamps of the two ranges differ;
  - another axis, or its stored ids, labels or members, differs;
  - the two models do not have the same datasets, with equal axes, dtype, entry type,
    qualifiers, quantity kind, unit system and units, or a dataset does not have the run axis
    as its `status_axis`;
  - a source position is `UNWRITTEN`;
  - a destination execution is not `UNWRITTEN`, or a destination row is not after the rows
    already written or skipped;
  - a named table is not in both models with the same columns (names, dtypes and units), does
    not cover both ranges, or has a source row that is not `WRITTEN`.
"""
function copy_outputs_range!(
    w::OutputsWriter,
    source::OutputsReader,
    model_name::AbstractString,
    source_positions::UnitRange{Int},
    destination_start::Int;
    tables::Vector{String} = String[],
)::Nothing
    _check_running(w)
    _check_two_artifacts(w, source)
    src = get_model(source, model_name)
    dst = _find_model(w.document, model_name)
    src_axis = _run_axis(src)
    dst_axis = _run_axis(dst)
    _check_run_axes(dst.name, src_axis, dst_axis)
    offset = destination_start - first(source_positions)
    destination_positions = source_positions .+ offset
    _check_range(
        "model $(dst.name): source positions", source_positions, axis_length(src_axis),
    )
    _check_range(
        "model $(dst.name): destination positions",
        destination_positions,
        axis_length(dst_axis),
    )
    _check_run_timestamps(
        dst.name, src_axis, dst_axis, source_positions, destination_positions,
    )
    HDF5.h5open(_h5_path(source), "r") do f
        run_axis_name = axis_name(dst_axis)
        _check_other_axes(f, w, src, dst, run_axis_name)
        _check_datasets(src, dst, run_axis_name)
        statuses = Dict{String, Vector{PartStatus.Value}}()
        for dataset in src.datasets
            expected = Tuple(_dataset_dims(_dataset_axes(src, dataset)))
            _check_stored(src.name, dataset, f[dataset_path(src.name, dataset)], expected)
            statuses[dataset.name] = _read_status(f, src, dataset)
            _check_statuses(
                !=(PartStatus.UNWRITTEN),
                statuses[dataset.name],
                source_positions,
                "model $(src.name): dataset $(dataset.name): source positions",
                "UNWRITTEN",
            )
        end
        for dataset in dst.datasets
            record = _record(w, dst.name, dataset.name)
            _check_destination(w, record, dst.name, dataset.name, destination_positions)
        end
        for name in tables
            _check_table(
                f, w, source, dst.name, name, source_positions, destination_positions,
            )
        end
        for dataset in dst.datasets
            _copy_dataset!(
                w, f, dst.name, dataset, statuses[dataset.name], source_positions, offset,
            )
        end
        for name in tables
            table = _find_table(w.document, dst.name, name)
            _copy_table!(w, f, dst.name, table, source_positions, destination_positions)
        end
    end
    return
end
