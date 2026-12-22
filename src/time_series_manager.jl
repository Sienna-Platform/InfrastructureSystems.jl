"""
Manages a system's time series data.

Wraps the [`Store`](@ref) holding both the arrays and their catalog (owner
associations and metadata) and enforces read-only mode. Owned by a `SystemData`;
user code reaches it through the system-level time series API rather than
directly.

`loaded_without_time_series = true` marks the manager of a System loaded without its
time series; see [`loaded_without_time_series`](@ref).
"""
mutable struct TimeSeriesManager <: AbstractTimeSeriesManager
    data_store::Store
    read_only::Bool
    loaded_without_time_series::Bool
end

function TimeSeriesManager(;
    data_store = nothing,
    in_memory = false,
    read_only = false,
    directory = nothing,
    compression = CompressionSettings(),
    loaded_without_time_series::Bool = false,
)
    if isnothing(directory) && haskey(ENV, TIME_SERIES_DIRECTORY_ENV_VAR)
        directory = ENV[TIME_SERIES_DIRECTORY_ENV_VAR]
    end

    if isnothing(data_store)
        # A scratch store (see `Store`). The catalog is `:memory` because a crash loses the
        # in-memory system anyway; it is written out when the system is serialized.
        data_store = if in_memory
            Store(; in_memory = true, compression = compression, catalog = :memory)
        else
            path = _scratch_store_path(directory)
            _open_scratch_store(path) do
                Store(; path = path, compression = compression, catalog = :memory)
            end
        end
    end
    return TimeSeriesManager(data_store, read_only, loaded_without_time_series)
end

"""
The [`Store`](@ref) holding this manager's time series arrays and their catalog.
"""
get_data_store(mgr::TimeSeriesManager) = mgr.data_store

"""
    loaded_without_time_series(mgr::TimeSeriesManager)

Return whether `mgr` belongs to a System loaded with `read_time_series_data = false`.

Adding, removing, or reading a series through such a manager throws one `ArgumentError`
that says so. Queries about which series exist, such as `has_time_series` and
`list_time_series_metadata`, answer as for an empty store.
"""
loaded_without_time_series(mgr::TimeSeriesManager) = mgr.loaded_without_time_series

_loaded_without_time_series(::Nothing) = false
_loaded_without_time_series(mgr::TimeSeriesManager) = loaded_without_time_series(mgr)
_loaded_without_time_series(owner::TimeSeriesOwners) =
    _loaded_without_time_series(get_time_series_manager(owner))

# (owner_id::Int, owner_type::String, owner_category::InfraStore.OwnerCategory)
# for the InfraStore binding. The owner is identified by its integer id.
function _infrastore_owner_args(owner::TimeSeriesOwners)
    return (
        get_id(owner),
        string(nameof(typeof(owner))),
        get_owner_category(owner),
    )
end

# The same identity without the type-name string, for the calls that never send it.
function _infrastore_owner_id_category(owner::TimeSeriesOwners)
    return (get_id(owner), get_owner_category(owner))
end

_feature_value(_, v::Union{Bool, Real, AbstractString}) = v

_feature_value(k, v) = throw(
    ArgumentError(
        "time series feature `$k` must be a Bool, Real, or String, got $(typeof(v))",
    ),
)

_infrastore_features(::Nothing) = nothing

function _infrastore_features(features::Dict)
    out = Dict{String, Any}()
    for (k, v) in features
        out[string(k)] = _feature_value(k, v)
    end
    return out
end

function _check_interval_supported(::Type{T}, interval) where {T <: TimeSeriesData}
    if T <: StaticTimeSeries && !isnothing(interval)
        throw(
            ArgumentError(
                "`interval` is not supported for $(nameof(T)); it is only valid for forecasts.",
            ),
        )
    end
    return
end

"""
Open a block of time series work and run `func` on it, inside a store transaction.
This is how many series are added: call `add_time_series!` on the yielded
[`TimeSeriesContext`](@ref) once per series and let the block do the batching.

Each addition goes straight to the store and returns its [`TimeSeriesKey`](@ref);
the store does the batching (see [`TimeSeriesContext`](@ref)), and the block pays
one catalog transaction for the whole run. It commits when `func` returns. Reads
inside the block see what the block has written.

If `func` throws, the transaction is rolled back and the whole block is undone,
**including removals**. A removal is recoverable only in here; outside a block the
store frees the array as soon as its last reference goes.

Blocks nest innermost-first: an inner block must finish before the one enclosing
it. An open block holds the store's write lock, so gather the data before opening
one.

```julia
time_series_transaction(mgr) do txn
    for (component, profile) in profiles
        add_time_series!(txn, component, profile)
    end
end
```
"""
function time_series_transaction(func::Function, mgr::TimeSeriesManager)
    return _time_series_transaction(func, mgr, no_owner_validation)
end

function _time_series_transaction(
    func::Function,
    mgr::TimeSeriesManager,
    owner_validator::Function,
)
    _throw_if_read_only(mgr)
    return _run_transaction(func, TimeSeriesContext(mgr, owner_validator))
end

function _run_transaction(func::Function, context::TimeSeriesContext)
    begin_transaction!(context)
    # `commit!` must stay inside the protected region: if it escaped the try,
    # `discard!` would never run on a commit failure and the store transaction
    # would be left open holding the write lock.
    result = try
        r = func(context)
        commit!(context)
        r
    catch
        discard!(context)
        rethrow()
    end
    return result
end

"""
    check_time_series_owner(owner, labels)

Extension point called before a series is attached to `owner`: every single add, direct
or through a transaction (so bulk adds reach it too), and every [`copy_time_series!`](@ref).
Throw to refuse the series.

Two paths do not call it. [`transform_single_time_series!`](@ref) derives forecasts from
`SingleTimeSeries` already checked on the same owner. The store-level
`add_time_series!(store, owner_id, owner_type, owner_category, ts)` names its owner by id
and has no owner object to pass, so its caller is responsible for the check. `labels` is the series being added, or, for a copy, the source's
[`TimeSeriesMetadata`](@ref) as it is, still naming the source's owner and the source's
series name; both carry the same label getters. So check the labels against `owner`, not
the name or the owner `labels` records. The default accepts everything; a package defines a
method for its own owner types to validate a series against its owner (for example its
units labels).
"""
check_time_series_owner(::TimeSeriesOwners, ::Union{TimeSeriesData, TimeSeriesMetadata}) =
    nothing

"""
Add a time series directly to the store, outside any transaction, and return its
[`TimeSeriesKey`](@ref). A single add is atomic on its own; to add many, open
[`time_series_transaction`](@ref) and call `add_time_series!` on the yielded
transaction, which makes the run atomic as a whole and lets the store write the
arrays in blocks.
"""
function add_time_series!(
    mgr::TimeSeriesManager,
    owner::TimeSeriesOwners,
    time_series::TimeSeriesData;
    features::Union{Nothing, Dict} = nothing,
)
    _throw_if_loaded_without_time_series(mgr, summary(time_series), summary(owner))
    _throw_if_read_only(mgr)
    check_time_series_owner(owner, time_series)
    return infrastore_add_time_series!(mgr, owner, time_series; features = features)
end

"""
Add a time series through an open transaction and return its
[`TimeSeriesKey`](@ref). If the block throws, the addition is rolled back with the
rest of it.

The same call as the direct one, with the block's atomicity and array blocking
around it — a run of these is what replaces a bulk add.
"""
function add_time_series!(
    context::TimeSeriesContext,
    owner::TimeSeriesOwners,
    time_series::TimeSeriesData;
    features::Union{Nothing, Dict} = nothing,
)
    _throw_if_closed(context)
    context.owner_validator(owner)
    check_time_series_owner(owner, time_series)
    return infrastore_add_time_series!(
        context.mgr,
        owner,
        time_series,
        context.params_cache,
        _scratch_batch!(context);
        features = features,
    )
end

"""
Add the same time series to multiple components through an open transaction. Only
one copy of the array is stored, but each component gets its own association row,
and so its own key: this returns a `Vector` of keys, one per component, in the
order of `components`.
"""
function add_time_series!(
    context::TimeSeriesContext,
    components,
    time_series::TimeSeriesData;
    features::Union{Nothing, Dict} = nothing,
)
    # One pass, then the emptiness check: `components` may be a single-pass
    # iterator, which a check up front would consume.
    keys = [
        add_time_series!(context, c, time_series; features = features)
        for c in components
    ]
    isempty(keys) && throw(
        ArgumentError(
            "`components` is empty; there is nothing to associate " *
            "$(summary(time_series)) with",
        ),
    )
    return keys
end

function clear_time_series!(mgr::TimeSeriesManager)
    _throw_if_read_only(mgr)
    clear_time_series!(get_data_store(mgr))
    return
end

function compact_time_series!(mgr::TimeSeriesManager)
    _throw_if_read_only(mgr)
    return compact_time_series!(get_data_store(mgr))
end

function clear_time_series!(mgr::TimeSeriesManager, component::TimeSeriesOwners)
    _throw_if_loaded_without_time_series(mgr, "time series", summary(component))
    _throw_if_read_only(mgr)
    owner_id, category = _infrastore_owner_id_category(component)
    # One owner-scoped clear (order-independent, so it is not blocked by the
    # core's SingleTimeSeries/DST removal guard).
    InfraStore.clear!(
        get_data_store(mgr).inner;
        owner_id = owner_id,
        owner_category = category,
    )
    @debug "Cleared time_series in $(summary(component))." _group =
        LOG_GROUP_TIME_SERIES
    return
end

get_time_series_key(
    mgr::TimeSeriesManager,
    component::TimeSeriesOwners,
    time_series_type::Type{<:TimeSeriesData},
    name::String;
    resolution::Union{Nothing, Dates.Period} = nothing,
    interval::Union{Nothing, Dates.Period} = nothing,
    features::Union{Nothing, Dict} = nothing,
) = infrastore_get_time_series_key(
    component,
    time_series_type,
    name;
    resolution = resolution,
    interval = interval,
    features = features,
)

list_time_series_metadata(
    mgr::TimeSeriesManager,
    component::TimeSeriesOwners;
    time_series_type::Union{Type{<:TimeSeriesData}, Nothing} = nothing,
    name::Union{String, Nothing} = nothing,
    resolution::Union{Nothing, Dates.Period} = nothing,
    interval::Union{Nothing, Dates.Period} = nothing,
    features::Union{Nothing, Dict} = nothing,
) = infrastore_owner_list_metadata(
    component;
    time_series_type = time_series_type,
    name = name,
    resolution = resolution,
    interval = interval,
    features = features,
)

"""
Remove the time series data for a component.

Throws an `ArgumentError` when nothing matched, matching the by-key removal below: a
by-name removal names one series, so a miss means the caller has the wrong
type/name/filters.
"""
function remove_time_series!(
    mgr::TimeSeriesManager,
    time_series_type::Type{<:TimeSeriesData},
    owner::TimeSeriesOwners,
    name::String;
    resolution::Union{Nothing, Dates.Period} = nothing,
    interval::Union{Nothing, Dates.Period} = nothing,
    features::Union{Nothing, Dict} = nothing,
)
    _throw_if_loaded_without_time_series(
        mgr,
        _time_series_label(time_series_type, name),
        summary(owner),
    )
    _throw_if_read_only(mgr)
    store = get_data_store(mgr)
    owner_id, category = _infrastore_owner_id_category(owner)
    feats = _infrastore_features(features)
    # Subset (partial) feature/resolution matching: each bulk catalog call
    # removes every stored series of the query type that contains at least the
    # requested features, in one store transaction — no per-key listing or
    # per-key transactions. The core refuses to remove a SingleTimeSeries whose
    # array still backs a DeterministicSingleTimeSeries; surface that as the
    # IS-level error.
    removed = try
        _infrastore_remove_by_filter!(
            store,
            time_series_type;
            owner_id = owner_id,
            owner_category = category,
            name = name,
            resolution = resolution,
            interval = interval,
            features = feats,
        )
    catch e
        # `catch`-block exception inspection: the DST-orphan guard can only fire for a
        # SingleTimeSeries removal. An InvalidParameterError raised for any other query
        # type — or for any other reason — must surface the store's own message.
        if e isa InfraStore.InvalidParameterError &&
           time_series_type <: SingleTimeSeries
            throw(
                ArgumentError(
                    "Cannot remove SingleTimeSeries '$name' because it is attached to a " *
                    "DeterministicSingleTimeSeries. Store reported: $(e.msg)"),
            )
        end
        rethrow()
    end
    # Matching nothing is a tolerated no-op, not an error: downstream "remove if present"
    # idioms (e.g. PowerSystemCaseBuilder clearing a service's requirement DST before
    # removing the service) rely on it. The by-key removal, which names one exact stored
    # association, is the strict form.
    iszero(removed) &&
        @debug "No time series matched" time_series_type name resolution interval features owner =
            summary(owner)
    return
end

"""
Remove exactly the time series that `key` identifies, and nothing else.

A key is a fully-resolved identity, so this takes the store's exact-key removal
path (whole-feature-set match) rather than the by-name subset filter: a sibling
series of the same type/name/resolution/interval whose features are a strict
superset of the key's is left in place.
"""
function remove_time_series!(
    mgr::TimeSeriesManager,
    owner::TimeSeriesOwners,
    key::TimeSeriesKey,
)
    _throw_if_loaded_without_time_series(mgr, summary(key), summary(owner))
    _throw_if_read_only(mgr)
    infrastore_remove_time_series!(get_data_store(mgr), owner, key)
    return
end

_time_series_label(::Type{T}, name::AbstractString) where {T <: TimeSeriesData} =
    "$(nameof(T)) time series \"$name\""

_loaded_without_time_series_message(series::AbstractString, owner::AbstractString) =
    "$series of $owner cannot be used: the System was loaded without time series " *
    "(read_time_series_data = false). Load it with read_time_series_data = true to " *
    "add, remove, or read time series."

function _throw_if_loaded_without_time_series(
    mgr::TimeSeriesManager,
    series::AbstractString,
    owner::AbstractString,
)
    if loaded_without_time_series(mgr)
        throw(ArgumentError(_loaded_without_time_series_message(series, owner)))
    end
    return
end

function _throw_if_loaded_without_time_series(
    owner::TimeSeriesOwners,
    ::Type{T},
    name::AbstractString,
) where {T <: TimeSeriesData}
    if _loaded_without_time_series(owner)
        message =
            _loaded_without_time_series_message(_time_series_label(T, name), summary(owner))
        throw(ArgumentError(message))
    end
    return
end

function _throw_if_read_only(mgr::TimeSeriesManager)
    _throw_if_loaded_without_time_series(mgr, "time series", "this System")
    if mgr.read_only
        throw(ArgumentError("Time series operation is not allowed in read-only mode."))
    end
end

function compare_values(
    match_fn::Union{Function, Nothing},
    x::TimeSeriesManager,
    y::TimeSeriesManager;
    compare_ids = false,
    exclude = Set{Symbol}(),
)
    # `read_only` can be changed during deserialization and is tested separately;
    # structural equality is the data store's count comparison.
    return compare_values(
        match_fn,
        get_data_store(x),
        get_data_store(y);
        compare_ids = compare_ids,
        exclude = exclude,
    )
end
