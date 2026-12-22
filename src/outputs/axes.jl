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

function axis_name(axis::AggregateAxis)
    if isempty(axis.subset)
        return axis.name
    end
    return string(axis.name, "__", axis.subset)
end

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
axis_length(axis::AggregateAxis) = axis.length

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
Return `true` when the axis needs `AxisData` or `AggregateAxisData` from the producer.
"""
takes_axis_data(::OutputAxis) = false
takes_axis_data(::ComponentAxis) = true
takes_axis_data(::AggregateAxis) = true

_is_time_axis(::OutputAxis) = false
_is_time_axis(::TimeAxis) = true

# The `status_axis` of a dataset with these axes.
function _expected_status_axis(axis_names::Vector{String})::String
    for name in (axis_name(ExecutionAxis), axis_name(TimeAxis))
        if name in axis_names
            return name
        end
    end
    return ""
end

function _expected_status_axis(axes::AbstractVector{<:OutputAxis})::String
    return _expected_status_axis(String[axis_name(axis) for axis in axes])
end

# The axis whose indices are the positions of the model.
function _run_axis(model::OutputsModel)::OutputAxis
    for has_role in (is_append_axis, _is_time_axis)
        i = findfirst(has_role, model.axes)
        if !isnothing(i)
            return model.axes[i]
        end
    end
    throw(
        ArgumentError(
            "model $(model.name) has no execution or time axis, so it has no positions",
        ),
    )
end

# Component and aggregate rows are entities; only they tell apart the rows of two datasets
# with the same entry type, qualifiers, and axis signature.
_is_entity_axis(::OutputAxis) = false
_is_entity_axis(::ComponentAxis) = true
_is_entity_axis(::AggregateAxis) = true

function _entity_axes(
    by_name::Dict{String, OutputAxis},
    model::OutputsModel,
    dataset::OutputDataset,
)
    return filter(_is_entity_axis, _dataset_axes(by_name, model, dataset))
end

# The indices of the datasets of `model` that share an entry type, qualifiers, and axis
# signature, one vector per group of two or more, in document order.
function _same_entry_type_groups(model::OutputsModel, by_name::Dict{String, OutputAxis})
    groups = Dict{Tuple{String, Dict{String, String}, Vector{String}}, Vector{Int}}()
    for (i, dataset) in enumerate(model.datasets)
        signature = _axis_signature(_dataset_axes(by_name, model, dataset))
        push!(
            get!(Vector{Int}, groups, (dataset.entry_type, dataset.qualifiers, signature)),
            i,
        )
    end
    return sort!([group for group in values(groups) if length(group) > 1]; by = first)
end

function _same_entry_type_prefix(model::OutputsModel, a::OutputDataset, b::OutputDataset)
    return "model $(model.name): datasets $(a.name) and $(b.name) of entry type $(a.entry_type) have the same qualifiers and axis signature"
end

# The same-entry-type rule without axis data: two datasets of one group share every row when
# they use the same axis at every component or aggregate position, unless one of those axes
# has no rows. With no such position, nothing tells their rows apart.
function _check_same_entry_type(model::OutputsModel)
    by_name = _axes_by_name(model)
    for group in _same_entry_type_groups(model, by_name)
        first_with = Dict{Vector{String}, Int}()
        for i in group
            entity_axes = _entity_axes(by_name, model, model.datasets[i])
            if any(axis -> iszero(axis_length(axis)), entity_axes)
                continue
            end
            names = String[axis_name(axis) for axis in entity_axes]
            if haskey(first_with, names)
                prefix = _same_entry_type_prefix(
                    model, model.datasets[first_with[names]], model.datasets[i])
                if isempty(names)
                    throw(
                        ArgumentError(
                            "$prefix and no component or aggregate axis, so a reader cannot tell them apart",
                        ),
                    )
                end
                throw(
                    ArgumentError(
                        "$prefix and the same component and aggregate axes ($(join(names, ", "))), so they share every row",
                    ),
                )
            end
            first_with[names] = i
        end
    end
    return
end

_parse_fill(::Type{T}, v::String) where {T <: AbstractFloat} = parse(T, v)
_parse_fill(::Type{T}, v::Real) where {T <: Real} = T(v)

function _check_dataset(model_name::String, model::OutputsModel, dataset::OutputDataset)
    where_ = "model $model_name: dataset $(dataset.name)"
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

function _status_axis_text(status_axis::String)::String
    if isempty(status_axis)
        return "null"
    end
    return repr(status_axis)
end

function _check_status_axes(model::OutputsModel)
    for dataset in model.datasets
        expected = _expected_status_axis(dataset.axes)
        if dataset.status_axis != expected
            throw(
                ArgumentError(
                    "model $(model.name): dataset $(dataset.name) has status_axis $(_status_axis_text(dataset.status_axis)), expected $(_status_axis_text(expected))",
                ),
            )
        end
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
    for dataset in model.datasets
        _check_dataset(model_name, model, dataset)
    end
    _check_unique(
        "model $model_name: duplicate dataset name",
        (dataset.name for dataset in model.datasets),
    )
    _check_same_entry_type(model)
    _check_unique(
        "model $model_name: duplicate table name",
        (table.name for table in get_tables(model)),
    )
    _check_unique(
        "model $model_name: duplicate attachment name",
        (attachment.name for attachment in model.attachments),
    )
    for table in get_tables(model)
        _check_unique(
            "model $model_name: table $(table.name) has a duplicate column name",
            (column.name for column in table.columns),
        )
    end
    return
end

function _check_listed_once(execution_order::Vector{String})
    listed = Set{String}()
    for name in execution_order
        if name in listed
            throw(ArgumentError("execution_order lists model \"$name\" more than once"))
        end
        push!(listed, name)
    end
    return
end

function _check_every_model_listed(doc::OutputsDocument)
    execution_order = get_simulation(doc).execution_order
    for model in doc.models
        if !(model.name in execution_order)
            throw(ArgumentError("execution_order does not list model \"$(model.name)\""))
        end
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
Check an outputs document. First check that each dataset's `status_axis` is its execution
axis, else its time axis, else `""`, and that the `execution_order` of a simulation document
repeats no model. These throw an `ArgumentError`. Then validate the document against the
outputs JSON schema. That step throws a `SchemaValidationError` of the OpenAPI runtime for a
value that breaks a schema rule. It throws `ArgumentError` for a value that has no schema
form, such as a duration that is not a whole number of minutes. Then apply the
cross-reference rules that the schema cannot express, which throw an `ArgumentError` that
names the model and the offending axis name or dataset name. One of them is that
`execution_order` lists every model of the document. Return `nothing`.

One rule is the same-entry-type rule: datasets of one model with the same entry type,
qualifiers, and [`axis_signature`](@ref) must not share a row. Without axis data, two such
datasets fail when they have no component or aggregate axis, or when they use the same axis
at every component or aggregate position and none of those axes has length 0.
[`open_outputs_writer`](@ref) and [`validate_components`](@ref) compare the rows.
"""
function validate_document(doc::OutputsDocument)
    # The schema holds these two rules too; these errors name the model and the dataset.
    foreach(_check_status_axes, doc.models)
    if has_simulation(doc)
        _check_listed_once(get_simulation(doc).execution_order)
    end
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
    if has_simulation(doc)
        _check_every_model_listed(doc)
    end
    for model in doc.models
        _check_model(doc, model)
    end
    return
end

const _MAX_LISTED_LABELS = 10

function _label_list(labels::Vector{String})
    if isempty(labels)
        return "none"
    end
    shown = join(repr.(first(labels, _MAX_LISTED_LABELS)), ", ")
    if length(labels) > _MAX_LISTED_LABELS
        return "$shown, and $(length(labels) - _MAX_LISTED_LABELS) more"
    end
    return shown
end

"""
Resolve `labels` to the ids and names of components of type `U` in `sys`. Return `(ids,
names)`: `ids` is a `Vector{Int}` with one id per label, never an empty vector for a
non-empty `labels`. `names` is a `Vector{String}`. A label that matches no component of type
`U` is an error: the domain method must throw and name the label. A type whose rows are not
entities has no method. A domain package adds methods for its system type and the entity
types it resolves. Without a method for `U`, throw an `ArgumentError` that names `U`, the
system type, and the first labels.
"""
function resolve_ids_and_names(sys, ::Type{U}, labels::Vector{String}) where {U}
    throw(
        ArgumentError(
            "entity type $U has no id resolution in a system of type $(typeof(sys)): no resolve_ids_and_names method takes $U; labels: $(_label_list(labels))",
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
