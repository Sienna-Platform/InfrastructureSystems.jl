"""
$(TYPEDSIGNATURES)
Return the window grid that `horizon` and `interval` give for the `SingleTimeSeries` that
components own at `resolution`. This function writes nothing.

Throws `ConflictingInputsError` in these conditions:

  - `horizon` or `interval` is not a positive whole multiple of `resolution`.
  - No component has a `SingleTimeSeries` at `resolution`.
  - `horizon` is longer than the shortest series.
  - The series give different initial timestamps or window counts.
"""
function derive_forecast_parameters(
    data::SystemData;
    horizon::Dates.Period,
    interval::Dates.Period,
    resolution::Dates.Period,
)
    horizon_steps = _window_steps("horizon", horizon, resolution)
    interval_steps = _window_steps("interval", interval, resolution)
    rows = InfraStore.static_summary(get_data_store(data).inner)
    filter!(rows) do r
        return r.owner_category == InfraStore.Component &&
               nameof(r.time_series_type) == :SingleTimeSeries &&
               r.resolution == resolution
    end
    if isempty(rows)
        throw(
            ConflictingInputsError(
                "no component SingleTimeSeries at resolution " *
                "$(Dates.canonicalize(resolution))",
            ),
        )
    end
    shortest = minimum(r.time_step_count for r in rows)
    if horizon_steps > shortest
        throw(
            ConflictingInputsError(
                "horizon $(Dates.canonicalize(horizon)) ($horizon_steps steps) exceeds the " *
                "SingleTimeSeries length $shortest",
            ),
        )
    end
    grids = unique(
        (r.initial_timestamp, div(r.time_step_count - horizon_steps, interval_steps) + 1) for
        r in rows
    )
    if length(grids) != 1
        throw(
            ConflictingInputsError(
                "SingleTimeSeries give different (initial_timestamp, window count) " *
                "pairs: $grids",
            ),
        )
    end
    initial_timestamp, count = only(grids)
    return ForecastParameters(;
        horizon = horizon,
        initial_timestamp = initial_timestamp,
        interval = interval,
        count = count,
        resolution = resolution,
    )
end

function _window_steps(label, period::Dates.Period, resolution::Dates.Period)
    if is_irregular_period(period) || is_irregular_period(resolution)
        throw(ConflictingInputsError("irregular periods are not supported: $label"))
    end
    ms = Dates.value(Dates.Millisecond(period))
    res_ms = Dates.value(Dates.Millisecond(resolution))
    if ms <= 0 || !iszero(ms % res_ms)
        throw(
            ConflictingInputsError(
                "$label $(Dates.canonicalize(period)) must be a positive whole multiple of " *
                "the resolution $(Dates.canonicalize(resolution))",
            ),
        )
    end
    return div(ms, res_ms)
end

# The columns of one InfraStore static reader group and the window that they hold.
struct _WindowGroup{G <: Union{Nothing, String}, B <: Array, W <: Vector}
    reader::InfraStore.StaticReader
    index::Int
    "The composite element type of the columns. It is `nothing` for scalar values."
    tag::G
    "`(step, value dims..., column)`"
    buffer::B
    "One view of `buffer` for each column."
    columns::W
end

"""
A reader that makes forecast windows from `SingleTimeSeries`. It has the accessors of
[`ForecastReader`](@ref). It holds one window for each series and reads only the steps that a
new window adds. Build it with
[`build_single_time_series_window_reader`](@ref).
"""
mutable struct SingleTimeSeriesWindowReader <: AbstractForecastReader
    parameters::ForecastParameters
    entries::Vector{StaticTimeSeriesReaderEntry}
    group_members::Vector{Vector{Int}}
    "The InfraStore readers of the groups, one for each series grid."
    static_readers::Vector{InfraStore.StaticReader}
    groups::Vector{_WindowGroup}
    "First row of the window in the buffers, on the window grid. It is 0 if there is none."
    first_row::Int
    "The name of the series."
    name::String
    "Each owner's entry index, by owner id. The first lookup builds it."
    owner_entries::Dict{Int, Int}
    "Owners that the reader cannot read, with the reason. A lookup of one is an error."
    unreadable::Dict{Int, String}
end

"""
$(TYPEDSIGNATURES)
Return the number of rows before the first window in a series that starts at
`initial_timestamp` and has `len` rows. Return `-1` if the series does not cover every
window of `parameters`.
"""
function get_window_row_offset(
    parameters::ForecastParameters,
    initial_timestamp::Dates.DateTime,
    len::Int,
)
    resolution_ms = Dates.value(Dates.Millisecond(parameters.resolution))
    lead_ms = Dates.value(parameters.initial_timestamp - initial_timestamp)
    offset = div(lead_ms, resolution_ms)
    horizon_steps = div(parameters.horizon, parameters.resolution)
    interval_ms = Dates.value(Dates.Millisecond(parameters.interval))
    last_row =
        offset + horizon_steps +
        (parameters.count - 1) * div(interval_ms, resolution_ms)
    if lead_ms < 0 || !iszero(lead_ms % resolution_ms) || len < last_row
        return -1
    end
    return offset
end

"""
$(TYPEDSIGNATURES)
Build a [`SingleTimeSeriesWindowReader`](@ref) over the `SingleTimeSeries` that components
own with `name` at the resolution of `parameters`. A series that does not cover every
window has no entry. A lookup of its owner is an error.

Throws `ConflictingInputsError` if the reader has entries and a nonzero interval is not a
positive whole multiple of the resolution.
"""
function build_single_time_series_window_reader(
    data::SystemData;
    parameters::ForecastParameters,
    name::AbstractString,
)
    rows = _component_rows(data, name)
    return _window_reader_from_rows(data, rows, parameters, name)
end

# The rows of the components for `name`, of all types and resolutions.
_component_rows(data::SystemData, name) = InfraStore.list_metadata(
    get_data_store(data).inner;
    owner_category = InfraStore.Component,
    name = name,
)

function _window_reader_from_rows(
    data::SystemData,
    rows,
    parameters::ForecastParameters,
    name,
)
    store = get_data_store(data)
    id_to_owner = _make_id_to_owner(data)
    covered = Dict{Int64, eltype(rows)}()
    grids = Set{Tuple{Dates.DateTime, Int}}()
    unreadable = Dict{Int, String}()
    for r in rows
        if nameof(r.time_series_type) != :SingleTimeSeries ||
           r.resolution != parameters.resolution
            continue
        end
        if get_window_row_offset(parameters, r.initial_timestamp, r.length) < 0
            unreadable[Int(r.owner_id)] =
                "SingleTimeSeries $(r.name) " *
                "(initial_timestamp $(r.initial_timestamp), length $(r.length)) does " *
                "not cover the windows of $parameters"
        else
            covered[r.id] = r
            push!(grids, (r.initial_timestamp, r.length))
        end
    end

    entries = StaticTimeSeriesReaderEntry[]
    group_members = Vector{Int}[]
    static_readers = InfraStore.StaticReader[]
    groups = _WindowGroup[]
    horizon_steps = div(parameters.horizon, parameters.resolution)
    # A static reader needs one grid. Series of one grid are covered or not together.
    for (initial_timestamp, len) in grids
        reader = InfraStore.build_static_reader(
            store.inner;
            owner_category = InfraStore.Component,
            resolution = parameters.resolution,
            name = name,
            initial_timestamp = initial_timestamp,
            length = len,
        )
        # The first step gives the element type and the shape of each buffer.
        InfraStore.static_read!(reader, parameters.initial_timestamp)
        push!(static_readers, reader)
        for (index, group) in enumerate(InfraStore.static_groups(reader))
            members = Int[]
            for (column, id) in enumerate(group.ids)
                row = covered[id]
                push!(
                    entries,
                    StaticTimeSeriesReaderEntry(
                        id_to_owner(Int(row.owner_id), row.owner_category),
                        _key_from_row(row),
                        length(groups) + 1,
                        column,
                    ),
                )
                push!(members, length(entries))
            end
            element_type = covered[first(group.ids)].element_type
            tag = nothing
            if !isempty(group.element_shape) &&
               InfraStore.is_composite_element_type(element_type)
                tag = element_type
            end
            push!(group_members, members)
            values = _decode_step(tag, InfraStore.static_values(reader, index))
            buffer = _window_buffer(values, horizon_steps)
            push!(
                groups,
                _WindowGroup(reader, index, tag, buffer, _column_windows(buffer)),
            )
        end
    end
    # A shift of the window by part of a step gives the values of another time.
    if !isempty(entries) && !iszero(parameters.interval)
        _window_steps("interval", parameters.interval, parameters.resolution)
    end
    return SingleTimeSeriesWindowReader(
        parameters,
        entries,
        group_members,
        static_readers,
        groups,
        0,
        name,
        Dict{Int, Int}(),
        unreadable,
    )
end

get_num_forecast_groups(reader::SingleTimeSeriesWindowReader) = length(reader.groups)

"""
$(TYPEDSIGNATURES)
Return the 1-based row, on the window grid, of the first step of the window at `timestamp`.
Throws `ConflictingInputsError` if `timestamp` is not `initial_timestamp + k*interval` for
`k in 0:count-1`.
"""
function get_window_start_row(parameters::ForecastParameters, timestamp::Dates.DateTime)
    offset = Dates.value(timestamp - parameters.initial_timestamp)
    interval_ms = Dates.value(Dates.Millisecond(parameters.interval))
    # A single-window grid can have a zero interval: its only start is the first.
    on_grid = parameters.count == 1 && iszero(offset)
    k = 0
    if interval_ms > 0
        k = div(offset, interval_ms)
        on_grid = offset >= 0 && iszero(offset % interval_ms) && k < parameters.count
    end
    if !on_grid
        throw(
            ConflictingInputsError(
                "$timestamp is not on the window grid: initial_timestamp " *
                "$(parameters.initial_timestamp), interval " *
                "$(Dates.canonicalize(parameters.interval)), count $(parameters.count)",
            ),
        )
    end
    return k * div(parameters.interval, parameters.resolution) + 1
end

function read_forecast_window!(
    reader::SingleTimeSeriesWindowReader,
    timestamp::Dates.DateTime,
)
    first_row = get_window_start_row(reader.parameters, timestamp)
    first_row == reader.first_row && return reader
    horizon_steps = div(reader.parameters.horizon, reader.parameters.resolution)
    # Keep the steps that the old and new window share. Read the other steps.
    shift = first_row - reader.first_row
    kept = 0
    if reader.first_row > 0 && 0 < shift < horizon_steps
        kept = horizon_steps - shift
    end
    # A failed read leaves mixed buffers. Forget the window until all steps are in.
    reader.first_row = 0
    if kept > 0
        foreach(group -> _shift_window!(group.buffer, shift, kept), reader.groups)
    end
    for step in (kept + 1):horizon_steps
        time = timestamp + (step - 1) * reader.parameters.resolution
        # One read of a static reader serves all of its groups.
        foreach(r -> InfraStore.static_read!(r, time), reader.static_readers)
        foreach(group -> _read_step!(group, step), reader.groups)
    end
    reader.first_row = first_row
    return reader
end

function _shift_window!(buffer::AbstractArray, shift::Int, kept::Int)
    for column in CartesianIndices(Base.tail(size(buffer))), step in 1:kept
        buffer[step, column] = buffer[step + shift, column]
    end
    return
end

# One step of the group's columns, decoded for a composite element type.
function _read_step!(group::_WindowGroup, step::Int)
    values = _decode_step(group.tag, InfraStore.static_values(group.reader, group.index))
    _write_step!(group.buffer, values, step)
    return
end

_decode_step(::Nothing, values) = values
_decode_step(tag::String, values) =
    InfraStore.decode_element_values(values, tag; types = _IS_ELEMENT_TYPES)

# `values` is (column, value dims...); the buffer is (step, value dims..., column).
_window_buffer(values::AbstractArray{T}, horizon_steps::Int) where {T} =
    Array{T}(undef, horizon_steps, Base.tail(size(values))..., size(values, 1))

function _write_step!(buffer::AbstractArray, values::AbstractVector, step::Int)
    for column in eachindex(values)
        buffer[step, column] = values[column]
    end
    return
end

function _write_step!(buffer::AbstractArray, values::AbstractArray, step::Int)
    for index in CartesianIndices(values)
        column, value_index = index[1], Base.tail(Tuple(index))
        buffer[step, value_index..., column] = values[index]
    end
    return
end

function get_forecast_group_windows(
    reader::SingleTimeSeriesWindowReader,
    group_index::Integer,
)
    iszero(reader.first_row) && throw(
        ArgumentError("call read_forecast_window! before reading window values"))
    return reader.groups[group_index].columns
end

# One contiguous time-first view per column.
_column_windows(buffer::AbstractArray) =
    [selectdim(buffer, ndims(buffer), c) for c in axes(buffer, ndims(buffer))]

get_forecast_group_entries(reader::SingleTimeSeriesWindowReader, group_index::Integer) =
    view(reader.entries, reader.group_members[group_index])

function get_forecast_window(reader::SingleTimeSeriesWindowReader, entry_index::Integer)
    entry = reader.entries[entry_index]
    return get_forecast_group_windows(reader, entry.group)[entry.column]
end

"""
One reader for the series `name` of a model that reads both types. It reads the stored
`Deterministic` forecast of an owner that has one. It makes windows from the
`SingleTimeSeries` of the other owners. It has the accessors of [`ForecastReader`](@ref).
The forecast groups come before the static groups. Build it with
[`build_forecast_window_reader`](@ref).
"""
mutable struct ForecastWindowReader <: AbstractForecastReader
    parameters::ForecastParameters
    parts::Vector{AbstractForecastReader}
    entries::Vector{Union{ForecastReaderEntry, StaticTimeSeriesReaderEntry}}
    "The name of the series."
    name::String
    "Each owner's entry index, by owner id. The first lookup builds it."
    owner_entries::Dict{Int, Int}
    "Owners that the reader cannot read, with the reason. A lookup of one is an error."
    unreadable::Dict{Int, String}
end

"""
$(TYPEDSIGNATURES)
Build a [`ForecastWindowReader`](@ref) for the series `name` of the components. `interval`
selects the stored forecasts, as in `build_forecast_reader`. The reader ignores
`DeterministicSingleTimeSeries` rows.

If no stored forecast has the `interval`, the build does not throw for it. The build does
not select the forecast of an owner that also has a `SingleTimeSeries`.

Throws `ConflictingInputsError` if a selected stored forecast is not on the grid of
`parameters`. The first timestamp and the interval must be equal. The horizon of the forecast
can be larger, but not shorter. A grid with one window accepts a zero interval. The build does
not check the window count: a read after the last stored window throws.

[`get_forecast_entry_index`](@ref) throws `ConflictingInputsError` for these owners:

  - An owner with a `Deterministic` and a `SingleTimeSeries` of this name at the resolution.
  - An owner with a `SingleTimeSeries` that does not cover the windows.
  - An owner with data of this name at other resolutions only.
  - An owner whose forecasts of this name at the resolution all have another interval.
"""
function build_forecast_window_reader(
    data::SystemData;
    parameters::ForecastParameters,
    name::AbstractString,
    interval::Union{Nothing, Dates.Period} = nothing,
)
    rows = _component_rows(data, name)
    forecasts = filter(rows) do r
        return nameof(r.time_series_type) == :Deterministic &&
               r.resolution == parameters.resolution
    end
    static = _window_reader_from_rows(data, rows, parameters, name)
    static_owners = union(
        (get_id(e.owner) for e in static.entries),
        keys(static.unreadable),
    )
    selected = filter(r -> _has_interval(r, interval), forecasts)
    # An owner with both types cannot be read, so it must not define or block the forecasts.
    readable = filter(r -> !(Int(r.owner_id) in static_owners), selected)
    _check_stored_grid(data, readable, parameters, name)
    parts = AbstractForecastReader[]
    # A grid with one window accepts forecasts of different intervals: one reader for each.
    for stored_interval in unique(r.interval for r in readable)
        push!(
            parts,
            build_forecast_reader(
                data,
                Deterministic;
                resolution = parameters.resolution,
                name = name,
                # A view at another interval must not stop the build.
                interval = stored_interval,
                lazy = true,
                native_only = true,
            ),
        )
    end
    # An error only for an owner that the caller looks up: a model can ignore this owner.
    _record_other_intervals!(static.unreadable, forecasts, selected, name, interval)
    for r in forecasts
        id = Int(r.owner_id)
        id in static_owners || continue
        static.unreadable[id] =
            "series $name has a Deterministic forecast and a " *
            "SingleTimeSeries at resolution " *
            "$(Dates.canonicalize(parameters.resolution)). The two are mutually " *
            "exclusive: store the actual data under another name and set " *
            "`time_series_names` in the DeviceModel or ServiceModel."
    end
    push!(parts, static)
    _record_other_resolutions!(static.unreadable, rows, name, parameters.resolution)
    entries = Union{ForecastReaderEntry, StaticTimeSeriesReaderEntry}[]
    for part in parts
        append!(entries, get_forecast_reader_entries(part))
    end
    return ForecastWindowReader(
        parameters,
        parts,
        entries,
        name,
        Dict{Int, Int}(),
        static.unreadable,
    )
end

# The caller's `interval` selects the stored forecasts.
_has_interval(row, ::Nothing) = true
_has_interval(row, interval::Dates.Period) = row.interval == interval

function _rows_by_owner(rows)
    grouped = Dict{Int, Vector{eltype(rows)}}()
    for r in rows
        push!(get!(() -> eltype(rows)[], grouped, Int(r.owner_id)), r)
    end
    return grouped
end

# An owner whose forecasts all have another interval has no entry. Record the reason.
function _record_other_intervals!(unreadable, forecasts, selected, name, interval)
    selected_owners = Set(Int(r.owner_id) for r in selected)
    for (id, owned) in _rows_by_owner(forecasts)
        id in selected_owners && continue
        stored = unique(Dates.canonicalize(r.interval) for r in owned)
        unreadable[id] =
            "series $name has no Deterministic forecast with interval " *
            "$(Dates.canonicalize(interval)). Stored intervals: $stored"
    end
    return
end

# The rows have the resolution of `parameters` and the interval of the caller.
function _check_stored_grid(data, selected, parameters::ForecastParameters, name)
    for r in selected
        # The interval of a single window has no meaning.
        same_interval =
            r.interval == parameters.interval ||
            (parameters.count == 1 && (iszero(r.interval) || iszero(parameters.interval)))
        if !same_interval || r.initial_timestamp != parameters.initial_timestamp ||
           r.horizon < parameters.horizon
            owner = _make_id_to_owner(data)(Int(r.owner_id), r.owner_category)
            throw(
                ConflictingInputsError(
                    "$(summary(owner)): the Deterministic forecast $name has " *
                    "the grid (initial_timestamp $(r.initial_timestamp), interval " *
                    "$(Dates.canonicalize(r.interval)), count $(r.count), horizon " *
                    "$(Dates.canonicalize(r.horizon)), resolution " *
                    "$(Dates.canonicalize(r.resolution))). The reader needs the grid " *
                    "$parameters.",
                ),
            )
        end
    end
    return
end

# An owner with data at other resolutions only has no entry. Record the reason.
function _record_other_resolutions!(unreadable, rows, name, resolution)
    readable = filter(
        r -> nameof(r.time_series_type) in (:Deterministic, :SingleTimeSeries),
        rows,
    )
    for (id, owned) in _rows_by_owner(readable)
        any(r -> r.resolution == resolution, owned) && continue
        available = unique(Dates.canonicalize(r.resolution) for r in owned)
        unreadable[id] =
            "series $name has no data at resolution " *
            "$(Dates.canonicalize(resolution)). Available resolutions: $available"
    end
    return
end

get_num_forecast_groups(reader::ForecastWindowReader) =
    sum(get_num_forecast_groups, reader.parts)

function read_forecast_window!(reader::ForecastWindowReader, timestamp::Dates.DateTime)
    get_window_start_row(reader.parameters, timestamp)
    for part in reader.parts
        read_forecast_window!(part, timestamp)
    end
    return reader
end

# The part that holds group `group_index`, and the group's index in it.
function _part_group(reader::ForecastWindowReader, group_index::Integer)
    remaining = group_index
    for part in reader.parts
        if remaining <= get_num_forecast_groups(part)
            return part, remaining
        end
        remaining -= get_num_forecast_groups(part)
    end
    throw(BoundsError(reader, group_index))
end

get_forecast_group_windows(reader::ForecastWindowReader, group_index::Integer) =
    get_forecast_group_windows(_part_group(reader, group_index)...)

get_forecast_group_entries(reader::ForecastWindowReader, group_index::Integer) =
    get_forecast_group_entries(_part_group(reader, group_index)...)

function get_forecast_window(reader::ForecastWindowReader, entry_index::Integer)
    remaining = entry_index
    for part in reader.parts
        if remaining <= length(part)
            return get_forecast_window(part, remaining)
        end
        remaining -= length(part)
    end
    throw(BoundsError(reader, entry_index))
end

const _WindowReader = Union{SingleTimeSeriesWindowReader, ForecastWindowReader}

function get_forecast_reader_timeline(reader::_WindowReader)
    return (;
        initial_timestamp = reader.parameters.initial_timestamp,
        resolution = reader.parameters.resolution,
        interval = reader.parameters.interval,
        count = reader.parameters.count,
    )
end

get_forecast_reader_entries(reader::_WindowReader) = reader.entries

Base.length(reader::_WindowReader) = length(reader.entries)

function get_forecast_entry_index(
    reader::_WindowReader,
    owner::TimeSeriesOwners,
)
    _check_readable(reader, owner)
    return _owner_entry_index(reader, owner)
end

function _check_readable(reader::_WindowReader, owner::TimeSeriesOwners)
    if haskey(reader.unreadable, get_id(owner))
        reason = reader.unreadable[get_id(owner)]
        throw(ConflictingInputsError("$(summary(owner)): $reason"))
    end
    return
end

"""
$(TYPEDSIGNATURES)
Throw the error that [`get_forecast_entry_index`](@ref) throws for an owner that the reader
cannot read. An owner that has no series in the reader is accepted. This function does not
query the store.
"""
function check_forecast_owner(reader::_WindowReader, owner::TimeSeriesOwners)
    _check_readable(reader, owner)
    if get(_owner_entries(reader), get_id(owner), nothing) == _AMBIGUOUS_OWNER_ENTRY
        throw(ArgumentError(_ambiguous_owner_message(reader, owner)))
    end
    return
end

_ambiguous_owner_message(reader::_WindowReader, owner) =
    "$(nameof(typeof(reader))) holds more than one series $(reader.name) of " *
    "$(summary(owner)). The series differ only in features, and this reader cannot " *
    "select by features. Store one of them under another name."
