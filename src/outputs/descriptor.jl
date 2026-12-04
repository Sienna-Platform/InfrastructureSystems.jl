"Upper bound of the byte size of one dataset chunk."
const MAX_CHUNK_BYTES = 1024 * 1024

_initial_chunk(axis::OutputAxis) = max(axis_length(axis), 1)
_initial_chunk(::ExecutionAxis) = 1

function _chunk_shape(axes::Vector{<:OutputAxis}, itemsize::Int)
    chunks = Int[_initial_chunk(axis) for axis in axes]
    shrinkable = [i for (i, axis) in enumerate(axes) if !is_append_axis(axis)]
    sort!(shrinkable; by = i -> (!shrinks_first(axes[i]), i))
    for i in shrinkable
        # Product of the other chunk lengths, capped at MAX_CHUNK_BYTES so it cannot overflow.
        others = 1
        for (j, len) in enumerate(chunks)
            if j != i
                others = min(others * min(len, MAX_CHUNK_BYTES), MAX_CHUNK_BYTES)
            end
        end
        chunks[i] = clamp(MAX_CHUNK_BYTES ÷ (itemsize * others), 1, chunks[i])
    end
    return chunks
end

"""
Build the `OutputDataset` of one entry. `container` is the output container name (for
example `"variables"`). `entry_type`, `component_type`, and `meta` give the dataset key; use
`""` for a dataset that has no component. `axes` gives the axes of the dataset in storage
order. `unit_system` is `IS.SU`, `IS.CU`, or `IS.NU`; `natural_units` gives the
`allowed_units` entry (for example `"rad"`) and is required only for `IS.NU`. The chunk size
is 1 on an append axis and at least 1 on every axis. A chunk holds at most
`MAX_CHUNK_BYTES`: the axes that `shrinks_first` marks shrink first, then the other
non-append axes in order.
"""
function dataset_descriptor(
    container::AbstractString,
    entry_type::AbstractString,
    component_type::AbstractString,
    meta::AbstractString,
    axes::Vector{<:OutputAxis};
    quantity_kind::AbstractString,
    unit_system,
    natural_units::AbstractString = "",
    dtype::String = "f64",
    filters::Vector{String} = ["shuffle", "deflate:3"],
)
    if !haskey(_DTYPES, dtype)
        throw(ArgumentError("unknown dtype \"$dtype\""))
    end
    return OutputDataset(
        String(container),
        String(entry_type),
        String(component_type),
        String(meta),
        String[axis_name(axis) for axis in axes],
        dtype,
        _DTYPES[dtype][2],
        String(quantity_kind),
        unit_system,
        output_units(unit_system, natural_units, entry_type),
        _chunk_shape(axes, sizeof(_DTYPES[dtype][1])),
        filters,
    )
end
