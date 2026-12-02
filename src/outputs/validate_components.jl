"""
Return the label that an outputs axis stores for a component or supplemental attribute: the
component name. A supplemental attribute type has no label rule in IS. A package that puts
attributes on a component axis implements `output_label` for its attribute types.
"""
function output_label end
output_label(c::InfrastructureSystemsComponent) = get_name(c)

function output_label(a::SupplementalAttribute)
    throw(
        ArgumentError(
            "supplemental attribute type $(typeof(a)) has no output label: implement IS.output_label for it",
        ),
    )
end

function _resolve_id(data::SystemData, id::Int, model_name, name, j::Int)
    # Components and supplemental attributes share one id stream, so an id names one object.
    if haskey(data.component_ids, id)
        return get_component(data, id)
    end
    try
        return get_supplemental_attribute(data, id)
    catch e
        e isa ArgumentError || rethrow()
        throw(
            ArgumentError(
                "$(_column_where(model_name, name, j)): id $id is neither a component nor a supplemental attribute of the System",
            ),
        )
    end
end

_column_where(model_name, name, j) = "model $model_name axis $name column $j"

function _check_column(
    model_name::AbstractString,
    name::AbstractString,
    j::Int,
    ids::Matrix{Int64},
    labels::Matrix{String},
    data::SystemData,
)
    for i in axes(ids, 2)
        id = ids[j, i]
        label = output_label(_resolve_id(data, id, model_name, name, j))
        if label != labels[j, i]
            throw(
                ArgumentError(
                    "$(_column_where(model_name, name, j)): id $id is named $label in the System, label is $(labels[j, i])",
                ),
            )
        end
    end
    return
end

function _validate_axis(
    ::HDF5.File,
    ::AbstractString,
    ::AbstractString,
    ::OutputAxis,
    ::SystemData,
)
    return
end

function _validate_axis(
    f::HDF5.File,
    model_name::AbstractString,
    name::AbstractString,
    axis::ComponentAxis,
    data::SystemData,
)
    axis_data = _read_axis_data(f, model_name, name, axis)
    _check_axis_data(model_name, name, axis, axis_data)
    for (j, column) in enumerate(axis.columns)
        if column.has_ids
            _check_column(model_name, name, j, axis_data.ids, axis_data.labels, data)
        end
    end
    return
end

"""
Check the component axes of the model `model_name` against `data`: for every column with
ids and every row, the label of the component or supplemental attribute with that id in
`data` (see `output_label`) must equal the stored label. Throw `ArgumentError` on the first
mismatch, missing id, or attribute type without a label rule. Return `nothing`.
The check is by id and label only, not by component type. Type checking belongs to the
domain layer.
"""
function validate_components(
    reader::OutputsReader,
    model_name::AbstractString,
    data::SystemData,
)
    model = _find_model(reader.document, model_name)
    HDF5.h5open(_h5_path(reader), "r") do f
        for axis in sort!(copy(model.axes); by = axis_name)
            _validate_axis(f, model_name, axis_name(axis), axis, data)
        end
    end
    return nothing
end
