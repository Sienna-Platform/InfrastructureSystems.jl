# Rows of one dataset that are not in HDF5 yet. They lie in one window: the rows of one HDF5
# chunk. `data` has the dims of the dataset with the status dimension set to `chunk`.
# `window_first` is the first row of the window, 0 when the buffer is empty. The buffer holds
# the rows `first_row:last_row`, and `pending[i]` is the status code of row
# `window_first + i - 1`. `length` is the number of rows of the dataset. The rows below
# `next_position` were written or skipped.
mutable struct _RowBuffer{T, N}
    data::Array{T, N}
    chunk::Int
    length::Int
    fill::T
    window_first::Int
    first_row::Int
    last_row::Int
    pending::Vector{UInt8}
    next_position::Int
end

function _RowBuffer(
    dims::NTuple{N, Int},
    status_dim::Int,
    chunk::Int,
    fill_value::T,
    next_position::Int,
) where {T, N}
    data = fill(fill_value, Base.setindex(dims, chunk, status_dim))
    pending = fill(UInt8(PartStatus.UNWRITTEN), chunk)
    return _RowBuffer{T, N}(
        data, chunk, dims[status_dim], fill_value, 0, 0, 0, pending, next_position,
    )
end

_has_rows(buffer::_RowBuffer) = !iszero(buffer.window_first)

# Marks rows that are skipped instead of written.
struct _SkippedRows end

_pending_status(::AbstractArray) = PartStatus.WRITTEN
_pending_status(::_SkippedRows) = PartStatus.SKIPPED

# Fill `destination` with the rows `positions` of `values`.
function _copy_rows!(
    destination::AbstractArray,
    ::_RowBuffer,
    values::AbstractArray,
    status_dim::Int,
    positions::UnitRange{Int},
)
    copyto!(destination, selectdim(values, status_dim, positions))
    return
end

function _copy_rows!(
    destination::AbstractArray,
    buffer::_RowBuffer,
    ::_SkippedRows,
    ::Int,
    ::UnitRange{Int},
)
    fill!(destination, buffer.fill)
    return
end

function _start_window!(buffer::_RowBuffer, window_first::Int, first_row::Int)
    fill!(buffer.data, buffer.fill)
    fill!(buffer.pending, UInt8(PartStatus.UNWRITTEN))
    buffer.window_first = window_first
    buffer.first_row = first_row
    return
end

# Put `rows` in the buffer and write each window that they complete or leave to HDF5. The
# caller checks that `rows` start at or after `next_position` and that `values` fit.
function _buffer!(
    record::DatasetRecord{_TimeStatus},
    buffer::_RowBuffer,
    rows::UnitRange{Int},
    values::Union{AbstractArray, _SkippedRows},
)
    status_dim = record.status_dim
    r = first(rows)
    while r <= last(rows)
        window_first = ((r - 1) ÷ buffer.chunk) * buffer.chunk + 1
        window_last = min(window_first + buffer.chunk - 1, buffer.length)
        if buffer.window_first != window_first
            _spill!(record, buffer)
            _start_window!(buffer, window_first, r)
        end
        segment = r:min(last(rows), window_last)
        in_window = segment .- (window_first - 1)
        _copy_rows!(
            selectdim(buffer.data, status_dim, in_window),
            buffer, values, status_dim, segment .- (first(rows) - 1),
        )
        fill!(view(buffer.pending, in_window), UInt8(_pending_status(values)))
        buffer.last_row = last(segment)
        if last(segment) == window_last
            _spill!(record, buffer)
        end
        r = last(segment) + 1
    end
    buffer.next_position = last(rows) + 1
    return
end

# Write the buffered rows to HDF5, publish their status codes, and empty the buffer. The rows
# of the window before `first_row` are not touched: a reopened writer has them in HDF5 only.
function _spill!(record::DatasetRecord{_TimeStatus}, buffer::_RowBuffer)
    if !_has_rows(buffer)
        return
    end
    rows = (buffer.first_row):(buffer.last_row)
    in_window = rows .- (buffer.window_first - 1)
    record.h5_dataset[_status_index(record, rows)...] =
        collect(selectdim(buffer.data, record.status_dim, in_window))
    _set_codes!(record.status, rows, view(buffer.pending, in_window))
    buffer.window_first = 0
    return
end
