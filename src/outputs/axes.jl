"""
Schema version string of `outputs.json`. IS writes it in each `OutputsDocument` that a
producer builds.
"""
const OUTPUTS_SCHEMA_VERSION = "0.1.0"

const _JSON_FILE_NAME = "outputs.json"
const _H5_FILE_NAME = "outputs.h5"
const _ARTIFACT_FILE_NAMES = (_JSON_FILE_NAME, _H5_FILE_NAME)
const _STAGING_SUFFIX = ".tmp"
# `write_outputs_document` writes the staging file next to `outputs.json`.
const _RESERVED_BUNDLE_NAMES =
    (_ARTIFACT_FILE_NAMES..., string(_JSON_FILE_NAME, _STAGING_SUFFIX))

"""
Return the axis name that a dataset uses to refer to the axis.
"""
axis_name(::Type{TimeAxis}) = "time"
axis_name(::Type{ExecutionAxis}) = "execution"
axis_name(::Type{HorizonAxis}) = "horizon"
axis_name(::TimeAxis) = axis_name(TimeAxis)
axis_name(::ExecutionAxis) = axis_name(ExecutionAxis)
axis_name(::HorizonAxis) = axis_name(HorizonAxis)
axis_name(axis::LabelAxis) = axis.name

function axis_name(axis::ComponentAxis)
    name = join((column.component_type for column in axis.columns), "__")
    if isempty(axis.subset)
        return name
    end
    return string(name, "__", axis.subset)
end

"""
Return the number of entries along the axis.
"""
axis_length(axis::TimeAxis) = axis.length
axis_length(axis::ExecutionAxis) = axis.count
axis_length(axis::HorizonAxis) = axis.horizon_count
axis_length(axis::ComponentAxis) = axis.length
axis_length(axis::LabelAxis) = length(axis.labels)

"""
Return the timestamps of the axis.
"""
function axis_timestamps(axis::TimeAxis)
    return [axis.initial_timestamp + (i - 1) * axis.resolution for i in 1:(axis.length)]
end

function axis_timestamps(axis::ExecutionAxis)
    return [axis.initial_timestamp + (i - 1) * axis.interval for i in 1:(axis.count)]
end

"""
Return `true` when the axis is the dimension that a writer fills one execution at a time.
"""
is_append_axis(::OutputAxis) = false
is_append_axis(::ExecutionAxis) = true

"""
Return `true` when the axis loses chunk length first, if a chunk is too large.
"""
shrinks_first(::OutputAxis) = false
shrinks_first(::TimeAxis) = true
shrinks_first(::HorizonAxis) = true

"""
Return `true` when the axis needs `AxisData` from the producer.
"""
takes_axis_data(::OutputAxis) = false
takes_axis_data(::ComponentAxis) = true

_component_columns(::OutputAxis) = ComponentAxisColumn[]
_component_columns(axis::ComponentAxis) = axis.columns

_parse_fill(::Type{T}, v::String) where {T <: AbstractFloat} = parse(T, v)
_parse_fill(::Type{T}, v::Real) where {T <: Real} = T(v)

function _check_dataset(model_name::String, model::OutputsModel, dataset::OutputDataset)
    key = dataset_key(dataset)
    where_ = "model $model_name: dataset $key"
    for name in dataset.axes
        if !_has_axis(model, name)
            throw(
                ArgumentError(
                    "$where_ uses axis \"$name\" absent from the model axes",
                ),
            )
        end
    end
    if length(dataset.chunks) != length(dataset.axes)
        throw(
            ArgumentError(
                "$where_ has $(length(dataset.chunks)) chunks for $(length(dataset.axes)) axes",
            ),
        )
    end
    # HDF5 accepts any positive chunk on a zero-length axis.
    for (name, chunk) in zip(dataset.axes, dataset.chunks)
        n = axis_length(_find_axis(model, name))
        if !iszero(n) && chunk > n
            throw(
                ArgumentError(
                    "$where_ has chunk $chunk on axis \"$name\", which is more than the axis length $n",
                ),
            )
        end
    end
    columns = [_component_columns(_find_axis(model, name)) for name in dataset.axes]
    filter!(!isempty, columns)
    if isempty(columns)
        if !isempty(dataset.component_type)
            throw(ArgumentError("$where_: component_type without a component axis"))
        end
    else
        expected_type = first(first(columns)).component_type
        if dataset.component_type != expected_type
            throw(
                ArgumentError(
                    "$where_: component_type \"$(dataset.component_type)\" differs from the component axis type \"$expected_type\"",
                ),
            )
        end
    end
    return
end

function _check_unique(message::AbstractString, names)
    seen = Set{String}()
    for name in names
        if name in seen
            throw(ArgumentError("$message \"$name\""))
        end
        push!(seen, name)
    end
    return
end

# The schema requires the execution and horizon axes and forbids a time axis under the flag.
function _check_realized_values(model_name::String, model::OutputsModel)
    if !model.supports_realized_values_post_calculation
        return
    end
    execution_axis = _find_axis(model, axis_name(ExecutionAxis))
    horizon_axis = _find_axis(model, axis_name(HorizonAxis))
    interval = Dates.value(get_interval(execution_axis))
    resolution = Dates.value(get_resolution(horizon_axis))
    if interval <= 0 || resolution <= 0 || !iszero(rem(interval, resolution))
        throw(
            ArgumentError(
                "model $model_name: supports_realized_values_post_calculation needs an execution interval that is a positive whole multiple of the horizon resolution, got interval $(get_interval(execution_axis)) and resolution $(get_resolution(horizon_axis))",
            ),
        )
    end
    if div(interval, resolution) > axis_length(horizon_axis)
        throw(
            ArgumentError(
                "model $model_name: supports_realized_values_post_calculation needs an execution interval $(get_interval(execution_axis)) of at most the horizon ($(axis_length(horizon_axis)) x $(get_resolution(horizon_axis)))",
            ),
        )
    end
    return
end

function _check_model(doc::OutputsDocument, model::OutputsModel)
    model_name = model.name
    if !haskey(doc.systems, model.source_data_uuid)
        throw(
            ArgumentError(
                "model $model_name: source_data_uuid \"$(model.source_data_uuid)\" is not in systems",
            ),
        )
    end
    _check_unique(
        "model $model_name: duplicate axis name",
        (axis_name(axis) for axis in model.axes),
    )
    _check_realized_values(model_name, model)
    paths = Dict{String, Tuple{String, String, String}}()
    for dataset in model.datasets
        key = dataset_key(dataset)
        _check_dataset(model_name, model, dataset)
        path = dataset_path(model_name, dataset)
        if haskey(paths, path)
            throw(
                ArgumentError(
                    "model $model_name: datasets $(paths[path]) and $key resolve to the same path \"$path\"",
                ),
            )
        end
        paths[path] = key
    end
    _check_unique(
        "model $model_name: duplicate table name",
        (table.name for table in model.tables),
    )
    _check_unique(
        "model $model_name: duplicate attachment name",
        (attachment.name for attachment in model.attachments),
    )
    for table in model.tables
        _check_unique(
            "model $model_name: table $(table.name) has a duplicate column name",
            (column.name for column in table.columns),
        )
    end
    return
end

# Default `check` of the outputs reader and writer.
_no_document_check(::Dict{String, Any}) = nothing

_plain_json(x::AbstractDict) =
    Dict{String, Any}(string(k) => _plain_json(v) for (k, v) in x)
_plain_json(x::AbstractVector) = Any[_plain_json(v) for v in x]
_plain_json(x) = x

# The JSON form of `doc` for a `check` function, as plain `Dict`s and `Vector`s.
_document_json(doc::OutputsDocument) = _plain_json(_encode_document(doc))::Dict{String, Any}

"""
Check an outputs document. First validate it against the outputs JSON schema. That step
throws a `SchemaValidationError` of the OpenAPI runtime for a value that breaks a schema
rule. It throws `ArgumentError` for a value that has no schema form, such as a duration that
is not a whole number of minutes. Then apply the cross-reference rules that the schema cannot
express, which throw an `ArgumentError` that names the model and the offending axis name or
dataset key. Return `nothing`.
"""
function validate_document(doc::OutputsDocument)
    _encode_document(doc)
    owners = Dict{String, String}()
    for (uuid, name) in doc.systems
        # On Windows, `joinpath(dir, "C:foo")` drops `dir`.
        if occursin(r"\A.:"s, name)
            throw(
                ArgumentError(
                    "system $uuid: bundle directory \"$name\" starts with a Windows drive prefix",
                ),
            )
        end
        # A file system that ignores case treats `OUTPUTS.JSON` as `outputs.json`.
        if lowercase(name) in _RESERVED_BUNDLE_NAMES
            throw(
                ArgumentError(
                    "system $uuid: bundle directory \"$name\" is the name of an artifact file",
                ),
            )
        end
        key = lowercase(name)
        if haskey(owners, key)
            throw(
                ArgumentError(
                    "systems $(owners[key]) and $uuid use the same bundle directory \"$name\"",
                ),
            )
        end
        owners[key] = uuid
    end
    if has_simulation(doc)
        for name in get_simulation(doc).execution_order
            if !any(model -> model.name == name, doc.models)
                throw(ArgumentError("execution_order entry \"$name\" is not in the models"))
            end
        end
    end
    _check_unique("document: duplicate model name", (model.name for model in doc.models))
    for model in doc.models
        _check_model(doc, model)
    end
    return
end

"""
Resolve `labels` to the ids and names of components of type `U` in `sys`. Return `(ids,
names)`: `ids` is a `Vector{Int}` with one id per label. `ids` is empty only when components of type
`U` have no ids. A label that matches no component of type `U` is an error: the domain method
must throw and name the label. `names` is a `Vector{String}`. A domain package adds methods
for its system type.
"""
function resolve_ids_and_names(sys, ::Type{U}, labels::Vector{String}) where {U}
    throw(
        ArgumentError(
            "resolve_ids_and_names is not implemented for system type $(typeof(sys)).",
        ),
    )
end

"""
Return the directory name of the system bundle with the given UUID. The `systems` map of an
`OutputsDocument` uses this name.
"""
function system_bundle_dirname(uuid::Union{Base.UUID, AbstractString})
    return "system-$(uuid)"
end
