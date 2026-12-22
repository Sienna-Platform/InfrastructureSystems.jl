"""
Handle of an artifact. It holds an `OutputsDocument`. The HDF5 file is opened for each read,
never held. Use `open_outputs_reader` to create one.
"""
struct OutputsReader
    dir::String
    document::OutputsDocument
end

"""
    open_outputs_reader(dir; check) -> OutputsReader

Read and validate `outputs.json` in `dir`. Call `check` on the JSON form of the document (a
`Dict{String, Any}`) after validation. `check` throws to reject the document. The default
does nothing. Check that `outputs.h5` exists and holds the status array of every dataset and
table (see [`PartStatus`](@ref)), and that the bundle directory of every declared system
exists. Warn when the status is `RUNNING`: the run is in progress or ended without a final
status, and datasets can be partly written.
"""
function open_outputs_reader(dir::AbstractString; check::Function = _no_document_check)
    doc = _read_artifact_document(dir, check)
    HDF5.h5open(joinpath(dir, _H5_FILE_NAME), "r") do f
        _check_status_arrays(f, dir, doc)
    end
    for (uuid, name) in doc.systems
        if !isdir(joinpath(dir, name))
            throw(
                ArgumentError(
                    "artifact $dir has no bundle directory \"$name\" for system $uuid",
                ),
            )
        end
    end
    if _is_running(doc)
        @warn "The artifact in $dir has status RUNNING: the run is not finished or ended without a final status. Datasets can be partly written."
    end
    return OutputsReader(String(dir), doc)
end

# The validated document of the artifact in `dir`, which holds both artifact files.
function _read_artifact_document(dir::AbstractString, check::Function)
    json_path = joinpath(dir, _JSON_FILE_NAME)
    if !isfile(json_path)
        throw(ArgumentError("artifact $dir has no $_JSON_FILE_NAME"))
    end
    doc = read_outputs_document(json_path)
    validate_document(doc)
    check(_document_json(doc))
    if !isfile(joinpath(dir, _H5_FILE_NAME))
        throw(ArgumentError("artifact $dir has no $_H5_FILE_NAME"))
    end
    return doc
end

function _check_status_arrays(f::HDF5.File, dir::AbstractString, doc::OutputsDocument)
    paths = String[]
    for model in doc.models
        for dataset in model.datasets
            push!(paths, _dataset_status_path(model.name, dataset.name))
        end
        for table in get_tables(model)
            push!(paths, _table_status_path(model.name, table.name))
        end
    end
    for path in paths
        if !haskey(f, path)
            throw(
                ArgumentError(
                    "artifact $dir has no status array $path; outputs files without status arrays are not read",
                ),
            )
        end
    end
    return
end

"Return the `OutputsDocument` of the artifact."
get_document(reader::OutputsReader) = reader.document

"Return the directory of the artifact."
get_directory(reader::OutputsReader) = reader.dir

"Return the sorted model names of the artifact."
function list_models(reader::OutputsReader)
    return sort!(String[model.name for model in reader.document.models])
end

"Return the dataset names of the model `model_name`, in document order."
function list_datasets(reader::OutputsReader, model_name::AbstractString)
    return String[
        dataset.name for dataset in _find_model(reader.document, model_name).datasets
    ]
end

"Return the table names of the model `model_name`."
function list_tables(reader::OutputsReader, model_name::AbstractString)
    return String[
        table.name for table in get_tables(_find_model(reader.document, model_name))
    ]
end

"""
$(TYPEDSIGNATURES)

Return the `OutputsModel` with the name `name`. Throw `ArgumentError` when the artifact has
no such model.
"""
function get_model(reader::OutputsReader, name::AbstractString)
    models = reader.document.models
    i = findfirst(model -> model.name == name, models)
    if isnothing(i)
        throw(ArgumentError("model $name is not in the artifact at $(reader.dir)"))
    end
    return models[i]
end

"Return the `OutputAxis` with the axis name `name` of the model `model_name`."
function get_axis(
    reader::OutputsReader,
    model_name::AbstractString,
    name::AbstractString,
)
    model = _find_model(reader.document, model_name)
    return _find_axis(model, name)
end

_h5_path(reader::OutputsReader) = joinpath(get_directory(reader), _H5_FILE_NAME)

# Axes without stored data (horizon, label) give empty AxisData.
function _read_axis_data(
    ::HDF5.File,
    ::AbstractString,
    ::AbstractString,
    ::Union{HorizonAxis, LabelAxis},
)
    return AxisData()
end

function _read_axis_data(
    f::HDF5.File,
    model_name::AbstractString,
    name::AbstractString,
    axis::ComponentAxis,
)
    g = f[axis_group(model_name, axis)]
    for dataset_name in ("ids", "labels")
        if !haskey(g, dataset_name)
            throw(
                ArgumentError(
                    "model $model_name: axis $name has no $dataset_name HDF5 dataset",
                ),
            )
        end
    end
    # `validate_components` checks the stored shape against the axis.
    try
        return AxisData(read(g["ids"]), read(g["labels"]))
    catch e
        e isa ArgumentError || rethrow()
        throw(ArgumentError("model $model_name: axis $name: $(e.msg)"))
    end
end

function _read_axis_data(
    f::HDF5.File,
    model_name::AbstractString,
    name::AbstractString,
    axis::AggregateAxis,
)
    g = f[axis_group(model_name, axis)]
    for dataset_name in ("labels", "member_ids", "member_offsets", "member_types")
        if !haskey(g, dataset_name)
            throw(
                ArgumentError(
                    "model $model_name: axis $name has no $dataset_name HDF5 dataset",
                ),
            )
        end
    end
    try
        return AggregateAxisData(
            read(g["labels"]),
            read(g["member_ids"]),
            read(g["member_offsets"]),
            read(g["member_types"]),
        )
    catch e
        e isa ArgumentError || rethrow()
        throw(ArgumentError("model $model_name: axis $name: $(e.msg)"))
    end
end

function _read_axis_data(
    f::HDF5.File,
    model_name::AbstractString,
    ::AbstractString,
    axis::Union{TimeAxis, ExecutionAxis},
)
    timestamps = [
        Dates.DateTime(1970) + Dates.Millisecond(ms) for
        ms in read(f[axis_group(model_name, axis)]["timestamps"])
    ]
    return AxisData(timestamps)
end

"""
Return the `AbstractAxisData` stored for the axis `name` of the model `model_name`. A time
or execution axis gives its stored timestamps, a component axis gives its ids and labels, an
aggregate axis gives an `AggregateAxisData`, and a horizon or label axis gives an empty
`AxisData`. Throw `ArgumentError` that names the model and the axis when a stored HDF5
dataset of a component or aggregate axis is missing or its data breaks a rule of its type.
"""
function read_axis_data(
    reader::OutputsReader,
    model_name::AbstractString,
    name::AbstractString,
)
    axis = get_axis(reader, model_name, name)
    return HDF5.h5open(_h5_path(reader), "r") do f
        return _read_axis_data(f, model_name, name, axis)
    end
end

# Selection on the execution dimension and whether the dimension remains.
_execution_selection(::Colon, ::Int) = (Colon(), true)

function _execution_selection(i::Int, n::Int)
    _check_range(i:i, n)
    return (i, false)
end

function _execution_selection(r::UnitRange{Int}, n::Int)
    _check_range(r, n)
    return (r, true)
end

function _check_range(r::UnitRange{Int}, n::Int)
    if isempty(r) || first(r) < 1 || last(r) > n
        throw(ArgumentError("execution $r is outside 1:$n"))
    end
    return
end

# Positions of the status axis that an `execution` selection covers.
_selected_positions(::Colon, n::Int) = 1:n
_selected_positions(i::Int, ::Int) = i:i
_selected_positions(r::UnitRange{Int}, ::Int) = r

# Element type of the array that read_dataset returns for each dtype.
function _decoded_type(dtype::String)
    if dtype == "bool"
        return Bool
    end
    return _column_storage_type(dtype)
end

_decode(::Type{Bool}, v) = map(Bool, v)
_decode(::Type{T}, v) where {T} = v

# The stored shape and element type match the document.
function _check_stored(
    model_name,
    dataset::OutputDataset,
    h5_dataset::HDF5.Dataset,
    expected::Tuple,
)
    if size(h5_dataset) != expected
        throw(
            ArgumentError(
                "model $model_name: dataset $(dataset.name) is stored with size $(size(h5_dataset)), the document expects $expected",
            ),
        )
    end
    dtype = get_dtype(dataset)
    storage = _DTYPES[dtype][1]
    if eltype(h5_dataset) != storage
        throw(
            ArgumentError(
                "model $model_name: dataset $(dataset.name) is stored as $(eltype(h5_dataset)), the document dtype $dtype expects $storage",
            ),
        )
    end
    return
end

# The stored status array, with every code checked.
function _status_array(f::HDF5.File, where_::String, path::String, expected::Int)
    h5 = f[path]
    if eltype(h5) != UInt8
        throw(
            ArgumentError(
                "$where_: status array is stored as $(eltype(h5)), expected UInt8",
            ),
        )
    end
    if length(h5) != expected
        throw(
            ArgumentError(
                "$where_: status array has length $(length(h5)), the document expects $expected",
            ),
        )
    end
    codes = read(h5)::Vector{UInt8}
    _decode_status(where_, codes)
    return _StatusArray(h5, codes)
end

function _status_array(f::HDF5.File, model::OutputsModel, dataset::OutputDataset)
    return _status_array(
        f,
        "model $(model.name): dataset $(dataset.name)",
        _dataset_status_path(model.name, dataset.name),
        _status_length(model, dataset),
    )
end

function _status_array(f::HDF5.File, model_name::AbstractString, table::OutputTable)
    return _status_array(
        f,
        "model $model_name: table $(table.name)",
        _table_status_path(model_name, table.name),
        table.length,
    )
end

_read_status(f::HDF5.File, model::OutputsModel, dataset::OutputDataset) =
    PartStatus.Value.(_status_array(f, model, dataset).codes)

_read_status(f::HDF5.File, model_name::AbstractString, table::OutputTable) =
    PartStatus.Value.(_status_array(f, model_name, table).codes)

# `unit` names the positions in the error and `advice` ends it.
function _check_written(
    where_::String,
    unit::String,
    advice::String,
    statuses::Vector{PartStatus.Value},
    selected::UnitRange{Int},
)
    positions = filter(p -> statuses[p] != PartStatus.WRITTEN, selected)
    if !isempty(positions)
        listing = _status_listing(positions, statuses[positions])
        throw(
            ArgumentError(
                "$where_: $unit $listing are not WRITTEN; read with require_written = false to get the stored values and $advice",
            ),
        )
    end
    return
end

"""
$(TYPEDSIGNATURES)

Return the [`PartStatus`](@ref) of each position of the status axis of the dataset
`dataset_name`: one per execution, one per time step for a dataset with a time axis and no
execution axis, and a single one for a dataset with neither.
"""
function read_part_status(
    reader::OutputsReader,
    model_name::AbstractString,
    dataset_name::AbstractString,
)::Vector{PartStatus.Value}
    model = _find_model(reader.document, model_name)
    dataset = _find_dataset(model, dataset_name)
    return HDF5.h5open(_h5_path(reader), "r") do f
        return _read_status(f, model, dataset)
    end
end

"""
$(TYPEDSIGNATURES)

Return the [`PartStatus`](@ref) of each row of the table `table_name`.
"""
function read_table_status(
    reader::OutputsReader,
    model_name::AbstractString,
    table_name::AbstractString,
)::Vector{PartStatus.Value}
    table = _find_table(reader.document, model_name, table_name)
    return HDF5.h5open(_h5_path(reader), "r") do f
        return _read_status(f, model_name, table)
    end
end

"""
    read_dataset(reader, model_name, dataset_name; execution = Colon(), require_written = true)
        -> (array, axis_names)

Read the dataset `dataset_name` in Julia order (the reverse of the document `axes`).
`axis_names` lists the axis names in the same order. `execution` (`Colon`, `Int`, or
`UnitRange`) selects along the execution axis only. An `Int` removes that axis from the
result. Throw `ArgumentError` when a selected position is not `WRITTEN`. With
`require_written = false`, return the stored values instead, which are the fill value at an
`UNWRITTEN` or `SKIPPED` position; [`read_part_status`](@ref) tells which positions those are.
Bool datasets return `Bool`. The element type of the array depends on the document
dtype, so the return type is not concrete. Use the method with a leading `T` for a concrete
return type.
"""
function read_dataset(
    reader::OutputsReader,
    model_name::AbstractString,
    dataset_name::AbstractString;
    execution = Colon(),
    require_written::Bool = true,
)
    dtype = get_dtype(_find_dataset(_find_model(reader.document, model_name), dataset_name))
    return read_dataset(
        _decoded_type(dtype),
        reader,
        model_name,
        dataset_name;
        execution = execution,
        require_written = require_written,
    )
end

"""
    read_dataset(T, reader, model_name, dataset_name; execution = Colon(), require_written = true)
        -> (array, axis_names)

Same as the method without `T`. `T` is the element type of the returned array
(`Float64` for dtype `f64`, `Bool` for dtype `bool`). The method throws if `T` does not match
the document dtype.
"""
function read_dataset(
    ::Type{T},
    reader::OutputsReader,
    model_name::AbstractString,
    dataset_name::AbstractString;
    execution = Colon(),
    require_written::Bool = true,
) where {T}
    model = _find_model(reader.document, model_name)
    dataset = _find_dataset(model, dataset_name)
    if _decoded_type(get_dtype(dataset)) !== T
        throw(
            ArgumentError(
                "model $model_name: dataset $dataset_name has dtype $(get_dtype(dataset)), not element type $T",
            ),
        )
    end
    names_julia = reverse(dataset.axes)
    idx = Any[Colon() for _ in names_julia]
    keep = trues(length(names_julia))
    dataset_axes = _dataset_axes(model, dataset)
    axes_julia = reverse(dataset_axes)
    pos = findfirst(is_append_axis, axes_julia)
    if isnothing(pos)
        if execution != Colon()
            throw(
                ArgumentError(
                    "model $model_name: dataset $dataset_name has no execution axis",
                ),
            )
        end
    else
        idx[pos], keep[pos] =
            _execution_selection(execution, axis_length(axes_julia[pos]))
    end
    expected = Tuple(_dataset_dims(dataset_axes))
    arr = HDF5.h5open(_h5_path(reader), "r") do f
        h5_dataset = f[dataset_path(model_name, dataset)]
        _check_stored(model_name, dataset, h5_dataset, expected)
        statuses = _read_status(f, model, dataset)
        if require_written
            _check_written(
                "model $model_name: dataset $dataset_name",
                "positions",
                "read_part_status to tell UNWRITTEN from SKIPPED",
                statuses,
                _selected_positions(execution, length(statuses)),
            )
        end
        return h5_dataset[idx...]
    end
    return _decode(T, arr)::Array{T}, names_julia[keep]
end

"""
    read_table(reader, model_name, table_name; require_written = true)

Return the columns of the table `table_name` of the model `model_name` as a `NamedTuple` of
vectors. Throw `ArgumentError` when a row is not `WRITTEN`. With `require_written = false`,
return the stored values instead; [`read_table_status`](@ref) tells which rows are `WRITTEN`.
"""
function read_table(
    reader::OutputsReader,
    model_name::AbstractString,
    table_name::AbstractString;
    require_written::Bool = true,
)
    table = _find_table(reader.document, model_name, table_name)
    column_values = HDF5.h5open(_h5_path(reader), "r") do f
        statuses = _read_status(f, model_name, table)
        if require_written
            _check_written(
                "model $model_name: table $table_name",
                "rows",
                "read_table_status to see each row's status",
                statuses,
                1:(table.length),
            )
        end
        return [
            read(f[string(table_group(model_name, table), "/", column.name)]) for
            column in table.columns
        ]
    end
    return NamedTuple{Tuple(Symbol(column.name) for column in table.columns)}(
        Tuple(
            _decode(_decoded_type(get_dtype(column)), v) for
            (column, v) in zip(table.columns, column_values)
        ),
    )
end

# Callable for `HDF5.h5open`: applies `f` to the attachment group of the opened file.
struct _AttachmentGroupReader{F <: Function} <: Function
    f::F
    path::String
    model_name::String
    attachment_name::String
end

function (r::_AttachmentGroupReader)(file::HDF5.File)
    if !haskey(file, r.path)
        throw(
            ArgumentError(
                "model $(r.model_name): attachment $(r.attachment_name) has no HDF5 group $(r.path)",
            ),
        )
    end
    return r.f(file[r.path])
end

"""
$(TYPEDSIGNATURES)

Call `f(group)` with the read-only HDF5 group of the attachment `attachment_name` of the
model `model_name`. Return the result of `f`. IS does not interpret the group. The file
closes when `f` returns or throws. Do not use the group outside `f`.
Throws `ArgumentError` when the attachment is not declared or its group is missing.
"""
function open_attachment(
    f::Function,
    reader::OutputsReader,
    model_name::AbstractString,
    attachment_name::AbstractString,
)
    get_attachment(_find_model(reader.document, model_name), attachment_name)
    group_reader = _AttachmentGroupReader(
        f,
        attachment_path(model_name, attachment_name),
        String(model_name),
        String(attachment_name),
    )
    return HDF5.h5open(group_reader, _h5_path(reader), "r")
end
