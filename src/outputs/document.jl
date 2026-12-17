# Storage type and default fill value of each dataset dtype (schema enum `Dtype`). Bool is
# stored as UInt8; the reader converts it back.
const _DTYPES = Dict(
    "f64" => (Float64, "NaN"),
    "f32" => (Float32, "NaN"),
    "i64" => (Int64, 0),
    "i32" => (Int32, 0),
    "bool" => (UInt8, false),
)

# Storage type of each table-column dtype (schema enum `ColumnDtype`). A string has no fixed
# size and no fill value, so only table columns allow "str"; datasets do not.
const _COLUMN_STORAGE_TYPES =
    merge(Dict{String, DataType}(k => v[1] for (k, v) in _DTYPES), Dict("str" => String))

_column_storage_type(dtype::String) = _COLUMN_STORAGE_TYPES[dtype]

function _find_model(doc::OutputsDocument, model_name::AbstractString)
    i = findfirst(model -> model.name == model_name, doc.models)
    if isnothing(i)
        throw(ArgumentError("unknown model $model_name"))
    end
    return doc.models[i]
end

function _has_axis(model::OutputsModel, name::AbstractString)
    return any(axis -> axis_name(axis) == name, model.axes)
end

function _find_axis(model::OutputsModel, name::AbstractString)
    i = findfirst(axis -> axis_name(axis) == name, model.axes)
    if isnothing(i)
        throw(ArgumentError("model $(model.name): unknown axis $name"))
    end
    return model.axes[i]
end

function _lookup_axis(
    by_name::Dict{String, OutputAxis},
    model::OutputsModel,
    name::AbstractString,
)
    if !haskey(by_name, name)
        throw(ArgumentError("model $(model.name): unknown axis $name"))
    end
    return by_name[name]
end

function _find_dataset(model::OutputsModel, name::AbstractString)
    i = findfirst(dataset -> dataset.name == name, model.datasets)
    if isnothing(i)
        throw(ArgumentError("model $(model.name): no dataset $name"))
    end
    return model.datasets[i]
end

_axes_by_name(model::OutputsModel) =
    Dict{String, OutputAxis}(axis_name(axis) => axis for axis in model.axes)

# The axes of the dataset in storage order, as the document `axes` list them.
_dataset_axes(model::OutputsModel, dataset::OutputDataset) =
    _dataset_axes(_axes_by_name(model), model, dataset)

function _dataset_axes(
    by_name::Dict{String, OutputAxis},
    model::OutputsModel,
    dataset::OutputDataset,
)
    return OutputAxis[_lookup_axis(by_name, model, name) for name in dataset.axes]
end

"""
$(TYPEDSIGNATURES)

Return the dataset of `model` with the name `name`. Throw `ArgumentError` when the model has
no such dataset. See also [`has_dataset`](@ref).
"""
get_dataset(model::OutputsModel, name::AbstractString) = _find_dataset(model, name)

"""
$(TYPEDSIGNATURES)

Return `true` when `model` has a dataset with the name `name`. See also
[`get_dataset`](@ref).
"""
has_dataset(model::OutputsModel, name::AbstractString) =
    any(dataset -> dataset.name == name, model.datasets)

"""
$(TYPEDSIGNATURES)

Return the `OutputAxis` objects of `dataset` in storage order, the order of the document
`axes`. `read_dataset` returns the axis names in Julia order, the reverse of this order.
"""
get_dataset_axes(model::OutputsModel, dataset::OutputDataset) =
    _dataset_axes(model, dataset)

"""
$(TYPEDSIGNATURES)

Return the column types of each component axis of `dataset`, in the order of the dataset
axes. Each inner vector holds the `component_type` of each column of one axis. See also
[`axis_signature`](@ref).
"""
function component_column_types(model::OutputsModel, dataset::OutputDataset)
    types = Vector{String}[]
    for axis in _dataset_axes(model, dataset)
        _push_column_types!(types, axis)
    end
    return types
end

_push_column_types!(::Vector{Vector{String}}, ::OutputAxis) = nothing

function _push_column_types!(types::Vector{Vector{String}}, axis::ComponentAxis)
    push!(types, _column_types(axis))
    return
end

_column_types(axis::ComponentAxis) =
    String[column.component_type for column in axis.columns]

"""
$(TYPEDSIGNATURES)

Return what each axis of `dataset` describes, in the order of the dataset axes: `"time"`,
`"execution"`, or `"horizon"`; `"component:"` and the column types joined with `,`;
`"label:"` and the axis name; `"aggregate:"` and the aggregate name without the subset.
Datasets of one model with the same entry type, qualifiers, and axis signature must not
share a row (see [`validate_document`](@ref)). See also
[`component_column_types`](@ref).
"""
axis_signature(model::OutputsModel, dataset::OutputDataset) =
    _axis_signature(_dataset_axes(model, dataset))

_axis_signature(axes::Vector{OutputAxis}) = String[_signature_part(axis) for axis in axes]

_signature_part(axis::Union{TimeAxis, ExecutionAxis, HorizonAxis}) = axis_name(axis)
_signature_part(axis::ComponentAxis) = string("component:", join(_column_types(axis), ","))
_signature_part(axis::LabelAxis) = string("label:", axis.name)
_signature_part(axis::AggregateAxis) = string("aggregate:", axis.name)

# Size of the dataset in Julia order: the reverse of the document `axes`.
_dataset_dims(axes::Vector{OutputAxis}) = reverse(Int[axis_length(axis) for axis in axes])

function _find_table(doc::OutputsDocument, model_name::AbstractString, name::AbstractString)
    tables = get_tables(_find_model(doc, model_name))
    i = findfirst(table -> table.name == name, tables)
    if isnothing(i)
        throw(ArgumentError("model $model_name: no table $name"))
    end
    return tables[i]
end

function _check_values_size(
    model_name::AbstractString,
    dataset_name::AbstractString,
    values::AbstractArray,
    expected::Tuple,
)
    if size(values) != expected
        throw(
            ArgumentError(
                "model $model_name: dataset $dataset_name values have size $(size(values)), expected $expected",
            ),
        )
    end
    return
end

"""
Return `true` when the document has simulation parameters.
"""
has_simulation(doc::OutputsDocument) = _has_simulation(doc.simulation)

_has_simulation(::Simulation.SimulationParams) = true
_has_simulation(::Simulation.NoSimulation) = false

"""
Return the `Simulation.SimulationParams` of the document. Throw an error when absent.
"""
get_simulation(doc::OutputsDocument) = _get_simulation(doc.simulation, get_kind(doc))

_get_simulation(simulation::Simulation.SimulationParams, ::String) = simulation

function _get_simulation(::Simulation.NoSimulation, kind::String)
    error("outputs document of kind $kind has no simulation parameters")
end

"""
Read an `outputs.json` file into an `OutputsDocument`. Throw
a `SchemaValidationError` of the OpenAPI runtime when the file does not satisfy the outputs
schema. Throw `ArgumentError` when a derived field (`group` or `path`) differs from the value
that IS derives, or when a timestamp is not a valid date and time.
"""
function read_outputs_document(path::AbstractString)
    return _decode_document(JSON.parse(read(path, String)))
end

"""
Write `doc` to `path` as pretty-printed JSON. Write a temporary file in the same directory,
then rename it to `path`. The rename replaces `path` in one operation. When the write or the
rename fails, `path` keeps its previous contents.
"""
function write_outputs_document(path::AbstractString, doc::OutputsDocument)
    json = _encode_document(doc)
    tmp = string(path, _STAGING_SUFFIX)
    try
        open(tmp, "w") do io
            JSON.json(io, json; pretty = 2)
        end
        # `mv` with `force = true` can delete `path` before it renames `tmp`.
        Base.Filesystem.rename(tmp, path)
    catch
        rm(tmp; force = true)
        rethrow()
    end
    return
end

"""
Return the document `doc` with `status` (and optionally `created_at`) replaced.
"""
function with_status(
    doc::OutputsDocument,
    status::Simulation.RunStatus.Value;
    created_at::TimeZones.ZonedDateTime = get_created_at(doc),
)
    return OutputsDocument(
        get_schema_version(doc),
        get_kind(doc),
        get_producer(doc),
        created_at,
        status,
        doc.systems,
        doc.simulation,
        doc.models,
    )
end

"""
Return the `units` string of the output schema for a unit system. A natural units entry
must give its `natural_units`; `entry_type` names the entry in the error.
"""
function output_units end
output_units(::SystemBaseUnit, ::AbstractString, ::AbstractString) = "pu"
output_units(::ComponentBaseUnit, ::AbstractString, ::AbstractString) = "pu"
function output_units(
    ::NaturalUnit,
    natural_units::AbstractString,
    entry_type::AbstractString,
)
    if isempty(natural_units)
        throw(
            ArgumentError("$entry_type is in natural units and gives no `natural_units`."),
        )
    end
    return String(natural_units)
end

"""
Return the HDF5 group of the axis: `/<model name>/axes/<axis name>`.
"""
axis_group(model_name::AbstractString, axis::OutputAxis) =
    "/$model_name/axes/$(axis_name(axis))"

"""
Return the HDF5 path of the dataset: `/<model name>/datasets/<dataset name>`.
"""
dataset_path(model_name::AbstractString, dataset::OutputDataset) =
    "/$model_name/datasets/$(dataset.name)"

"""
Return the HDF5 group of the table: `/<model name>/tables/<table name>`.
"""
table_group(model_name::AbstractString, table::OutputTable) =
    "/$model_name/tables/$(table.name)"

"""
Return the HDF5 group of the attachment: `/<model name>/attachments/<attachment name>`.
"""
attachment_path(model_name::AbstractString, attachment_name::AbstractString) =
    "/$model_name/attachments/$attachment_name"

"""
Return `true` if the `OutputsModel` has an attachment with the given name.
"""
has_attachment(model::OutputsModel, name::AbstractString) =
    any(attachment -> attachment.name == name, model.attachments)

"""
Return the attachment of the `OutputsModel` with the given name. Throws `ArgumentError` if none exists.
"""
function get_attachment(model::OutputsModel, name::AbstractString)
    i = findfirst(attachment -> attachment.name == name, model.attachments)
    if isnothing(i)
        throw(ArgumentError("model $(model.name): no attachment $name"))
    end
    return model.attachments[i]
end
