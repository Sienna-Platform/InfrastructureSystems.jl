"""
Supertype for production variable cost curve representations.

A [`ValueCurveWithUnits`](@ref) that additionally carries a `vom_cost`.

Concrete subtypes are [`CostCurve`](@ref) and [`EnergyInputCurve`](@ref).
"""
abstract type ProductionVariableCostCurve{
    T <: ValueCurve,
    U <: AbstractUnitSystem,
    Y <: Unitful.Units,
} <: ValueCurveWithUnits{T, U, _MW, Y} end

"Get the variable operation and maintenance cost in currency/(power_units h)"
get_vom_cost(cost::ProductionVariableCostCurve) = cost.vom_cost

"""
$(TYPEDEF)
$(TYPEDFIELDS)

    CostCurve(value_curve)
    CostCurve(value_curve, power_units)
    CostCurve(value_curve, vom_cost)
    CostCurve(value_curve, power_units, vom_cost)
    CostCurve(; value_curve, power_units, vom_cost)

Direct representation of the variable operation cost of a power plant in currency. Composed
of a [`ValueCurve`](@ref) that may represent input-output, incremental, or average rate
data. The x-axis is power, stored on the basis given by the second type parameter
`U <: AbstractUnitSystem`; `power_units` at construction is the singleton instance `U()`
(default `NaturalUnit()`). The y-axis is currency per hour (`USD/h`), which has no basis.
"""
struct CostCurve{T <: ValueCurve, U <: AbstractUnitSystem} <:
       ProductionVariableCostCurve{T, U, _USD_PER_HOUR}
    "The underlying `ValueCurve` representation of this `ProductionVariableCostCurve`"
    value_curve::T
    "(default of 0) Additional proportional Variable Operation and Maintenance Cost in
    \$/(power_unit h), represented as a [`LinearCurve`](@ref)"
    vom_cost::LinearCurve

    CostCurve{T, U}(value_curve::T, vom_cost::LinearCurve) where {T, U} =
        new{T, U}(value_curve, vom_cost)
end

CostCurve{T, U}(;
    value_curve::T,
    vom_cost::LinearCurve = LinearCurve(0.0),
) where {T, U} = CostCurve{T, U}(value_curve, vom_cost)

# Outer constructors — default U = NaturalUnit when not specified
CostCurve(value_curve::T) where {T <: ValueCurve} =
    CostCurve{T, NaturalUnit}(; value_curve)
CostCurve(value_curve::T, vom_cost::LinearCurve) where {T <: ValueCurve} =
    CostCurve{T, NaturalUnit}(; value_curve, vom_cost)
CostCurve(
    value_curve::T,
    power_units::U,
) where {T <: ValueCurve, U <: AbstractUnitSystem} =
    CostCurve{T, U}(; value_curve)
CostCurve(
    value_curve::T,
    power_units::U,
    vom_cost::LinearCurve,
) where {T <: ValueCurve, U <: AbstractUnitSystem} =
    CostCurve{T, U}(; value_curve, vom_cost)

# Keyword-based constructor exposing `power_units`, replacing the former field default.
function CostCurve(;
    value_curve,
    power_units::AbstractUnitSystem = NaturalUnit(),
    vom_cost::LinearCurve = LinearCurve(0.0),
)
    return CostCurve{typeof(value_curve), typeof(power_units)}(; value_curve, vom_cost)
end

"Get a `CostCurve` representing zero variable cost (NaturalUnit)"
Base.zero(::Type{CostCurve}) = CostCurve(zero(ValueCurve))
"Get a `CostCurve` representing zero variable cost, preserving the unit system of `c`"
Base.zero(::CostCurve{T, U}) where {T, U} = CostCurve(zero(ValueCurve), U())

"""
`CostCurve{T}` with any unit system. Equivalent to `CostCurve{T, U} where U`;
use at `isa` sites where the unit-system parameter doesn't matter.
"""
const AnyCostCurve{T} = CostCurve{T, U} where {U <: AbstractUnitSystem}

"""
$(TYPEDEF)
$(TYPEDFIELDS)

    EnergyInputCurve(value_curve, energy_input_units, energy_input_cost, energy_input_cost_units)
    EnergyInputCurve(value_curve, energy_input_units, energy_input_cost_time_series, energy_input_cost_units)
    EnergyInputCurve(value_curve, energy_input_units, energy_input_cost, energy_input_cost_units, startup_energy_input_offtake, vom_cost)
    EnergyInputCurve(value_curve, power_units, energy_input_units, energy_input_cost, energy_input_cost_units)
    EnergyInputCurve(value_curve, power_units, energy_input_units, energy_input_cost, energy_input_cost_units, startup_energy_input_offtake, vom_cost)
    EnergyInputCurve(value_curve, power_units, energy_input_units, energy_input_cost, energy_input_cost_units, startup_energy_input_offtake, vom_cost, energy_input_type)
    EnergyInputCurve(; value_curve, power_units, energy_input_units, energy_input_cost, energy_input_cost_time_series, energy_input_cost_units, startup_energy_input_offtake, vom_cost, energy_input_type)

Representation of the variable operation cost of a power plant in terms of the energy it
takes in, coupled with a conversion factor between that energy and currency. Composed of a
[`ValueCurve`](@ref) that may represent input-output, incremental, or average rate data.
`energy_input_type` says what the input is: `EnergyInputType.FUEL` (the default)
for fuel the device burns, or `EnergyInputType.HEAT` for heat it receives, such as a steam
turbine fed by a heat recovery steam generator.

The x-axis is power, stored on the basis given by the second type parameter
`U <: AbstractUnitSystem`; `power_units` at construction is the singleton instance `U()`
(default `NaturalUnit()`). The y-axis is energy input per hour, which has no basis:
`energy_input_units` names the input quantity (`u"MMBtu"`, `u"GJ"`, `u"L"`, ...) and has no
default, since an unstated unit is ambiguous. `energy_input_cost` and its time series are in
`energy_input_cost_units`, the fourth type parameter `P`: currency per a unit of the same
quantity as `energy_input_units` (`u"USD/GJ"` for a heat rate in `u"MMBtu"`). It has no
default either. Exactly one of `energy_input_cost` or `energy_input_cost_time_series` must be
provided.
"""
struct EnergyInputCurve{
    T <: ValueCurve,
    U <: AbstractUnitSystem,
    Y <: Unitful.Units,
    P <: Unitful.Units,
} <: ProductionVariableCostCurve{T, U, Y}
    "The underlying `ValueCurve` representation of this `ProductionVariableCostCurve`"
    value_curve::T
    "A fixed energy input cost; mutually exclusive with `energy_input_cost_time_series`"
    energy_input_cost::Union{Nothing, Float64}
    "The [`TimeSeriesKey`](@ref) to an energy input cost time series; mutually exclusive with `energy_input_cost`"
    energy_input_cost_time_series::Union{Nothing, ScalarTimeSeriesKey}
    "(default of 0) Energy input consumed at unit startup. Additional cost to the startup costs and related only to the initial energy input required to start the unit.
    represented as a [`LinearCurve`](@ref)"
    startup_energy_input_offtake::LinearCurve
    "(default of 0) Additional proportional Variable Operation and Maintenance Cost in \$/(power_unit h)
    represented as a [`LinearCurve`](@ref)"
    vom_cost::LinearCurve
    "(default `EnergyInputType.FUEL`) What the curve's input is, an `EnergyInputType`"
    energy_input_type::EnergyInputType.Value

    function EnergyInputCurve{T, U, Y, P}(
        value_curve::T,
        energy_input_cost::Union{Nothing, Float64},
        energy_input_cost_time_series::Union{Nothing, TimeSeriesKey},
        startup_energy_input_offtake::LinearCurve,
        vom_cost::LinearCurve,
        energy_input_type::EnergyInputType.Value,
    ) where {T, U, Y, P}
        if isnothing(energy_input_cost) == isnothing(energy_input_cost_time_series)
            throw(
                ArgumentError(
                    "EnergyInputCurve requires exactly one of energy_input_cost (fixed) or " *
                    "energy_input_cost_time_series (time-varying); got " *
                    "energy_input_cost=$energy_input_cost, energy_input_cost_time_series=$energy_input_cost_time_series",
                ),
            )
        end
        return new{T, U, Y, P}(value_curve, energy_input_cost,
            energy_input_cost_time_series,
            startup_energy_input_offtake, vom_cost, energy_input_type)
    end
end

EnergyInputCurve{T, U, Y, P}(;
    value_curve::T,
    energy_input_cost::Union{Nothing, Float64} = nothing,
    energy_input_cost_time_series::Union{Nothing, TimeSeriesKey} = nothing,
    startup_energy_input_offtake::LinearCurve = LinearCurve(0.0),
    vom_cost::LinearCurve = LinearCurve(0.0),
    energy_input_type::EnergyInputType.Value = EnergyInputType.FUEL,
) where {T, U, Y, P} =
    EnergyInputCurve{T, U, Y, P}(value_curve, energy_input_cost,
        energy_input_cost_time_series,
        startup_energy_input_offtake, vom_cost, energy_input_type)

# The y-axis is energy input per hour; callers name the input quantity.
_energy_input_rate_type(energy_input_units::Unitful.Units) =
    typeof(energy_input_units / Unitful.hr)

# The price unit is currency per a unit of the input's own quantity; nothing is converted.
function _energy_input_cost_unit_type(
    energy_input_units::Unitful.Units,
    energy_input_cost_units::Unitful.Units,
)
    expected = Unitful.dimension(CommodityUnits.USD) / Unitful.dimension(energy_input_units)
    if Unitful.dimension(energy_input_cost_units) != expected
        throw(
            ArgumentError(
                "energy_input_cost_units $energy_input_cost_units is not currency per a " *
                "unit of the energy input quantity $energy_input_units",
            ),
        )
    end
    return typeof(energy_input_cost_units)
end

_normalize_energy_input_cost(::Nothing) = nothing
_normalize_energy_input_cost(x::Real) = Float64(x)

# Which field a positionally supplied energy input cost lands in: the fixed value and the
# time series key are separate fields, so the routing is dispatched, not branched.
_energy_input_cost_kwargs(energy_input_cost::Real) =
    (; energy_input_cost = _normalize_energy_input_cost(energy_input_cost))
_energy_input_cost_kwargs(energy_input_cost::TimeSeriesKey) =
    (; energy_input_cost_time_series = energy_input_cost)

# Outer constructors — mirror the CostCurve style
EnergyInputCurve(
    value_curve::T,
    energy_input_units::Unitful.Units,
    energy_input_cost::Union{Real, TimeSeriesKey},
    energy_input_cost_units::Unitful.Units,
) where {T <: ValueCurve} = EnergyInputCurve(
    value_curve, NaturalUnit(), energy_input_units, energy_input_cost,
    energy_input_cost_units)

EnergyInputCurve(
    value_curve::T,
    energy_input_units::Unitful.Units,
    energy_input_cost::Union{Real, TimeSeriesKey},
    energy_input_cost_units::Unitful.Units,
    startup_energy_input_offtake::LinearCurve,
    vom_cost::LinearCurve,
) where {T <: ValueCurve} = EnergyInputCurve(
    value_curve, NaturalUnit(), energy_input_units, energy_input_cost,
    energy_input_cost_units, startup_energy_input_offtake, vom_cost)

EnergyInputCurve(
    value_curve::T,
    ::U,
    energy_input_units::Unitful.Units,
    energy_input_cost::Union{Real, TimeSeriesKey},
    energy_input_cost_units::Unitful.Units,
) where {T <: ValueCurve, U <: AbstractUnitSystem} =
    EnergyInputCurve{
        T,
        U,
        _energy_input_rate_type(energy_input_units),
        _energy_input_cost_unit_type(energy_input_units, energy_input_cost_units),
    }(;
        value_curve,
        _energy_input_cost_kwargs(energy_input_cost)...,
    )

EnergyInputCurve(
    value_curve::T,
    power_units::U,
    energy_input_units::Unitful.Units,
    energy_input_cost::Union{Real, TimeSeriesKey},
    energy_input_cost_units::Unitful.Units,
    startup_energy_input_offtake::LinearCurve,
    vom_cost::LinearCurve,
) where {T <: ValueCurve, U <: AbstractUnitSystem} = EnergyInputCurve(
    value_curve,
    power_units,
    energy_input_units,
    energy_input_cost,
    energy_input_cost_units,
    startup_energy_input_offtake,
    vom_cost,
    EnergyInputType.FUEL,
)

EnergyInputCurve(
    value_curve::T,
    ::U,
    energy_input_units::Unitful.Units,
    energy_input_cost::Union{Real, TimeSeriesKey},
    energy_input_cost_units::Unitful.Units,
    startup_energy_input_offtake::LinearCurve,
    vom_cost::LinearCurve,
    energy_input_type::EnergyInputType.Value,
) where {T <: ValueCurve, U <: AbstractUnitSystem} =
    EnergyInputCurve{
        T,
        U,
        _energy_input_rate_type(energy_input_units),
        _energy_input_cost_unit_type(energy_input_units, energy_input_cost_units),
    }(;
        value_curve,
        _energy_input_cost_kwargs(energy_input_cost)...,
        startup_energy_input_offtake,
        vom_cost,
        energy_input_type,
    )

function EnergyInputCurve(;
    value_curve,
    power_units::AbstractUnitSystem = NaturalUnit(),
    energy_input_units::Unitful.Units,
    energy_input_cost::Union{Nothing, Real} = nothing,
    energy_input_cost_time_series::Union{Nothing, TimeSeriesKey} = nothing,
    energy_input_cost_units::Unitful.Units,
    startup_energy_input_offtake::LinearCurve = LinearCurve(0.0),
    vom_cost::LinearCurve = LinearCurve(0.0),
    energy_input_type::EnergyInputType.Value = EnergyInputType.FUEL,
)
    return EnergyInputCurve{
        typeof(value_curve),
        typeof(power_units),
        _energy_input_rate_type(energy_input_units),
        _energy_input_cost_unit_type(energy_input_units, energy_input_cost_units),
    }(;
        value_curve,
        energy_input_cost = _normalize_energy_input_cost(energy_input_cost),
        energy_input_cost_time_series,
        startup_energy_input_offtake,
        vom_cost,
        energy_input_type,
    )
end

# There is no `zero(::Type{EnergyInputCurve})`: it would have to pick an input unit.
"Get an `EnergyInputCurve` representing zero energy input and zero cost, preserving the units and input type of `c`"
Base.zero(c::EnergyInputCurve{T, U}) where {T, U} = EnergyInputCurve(;
    value_curve = zero(ValueCurve),
    power_units = U(),
    energy_input_units = get_energy_input_units(c),
    energy_input_cost = 0.0,
    energy_input_cost_units = get_energy_input_cost_units(c),
    energy_input_type = get_energy_input_type(c),
)

"Get the units of the energy input quantity, e.g. `u\"MMBtu\"`; see [`get_energy_input_cost_units`](@ref) for the price unit"
get_energy_input_units(c::EnergyInputCurve) = get_y_units(c) * Unitful.hr

"Get the units `energy_input_cost` and its time series are in, e.g. `u\"USD/GJ\"`"
get_energy_input_cost_units(
    ::EnergyInputCurve{T, U, Y, P},
) where {T, U, Y, P} = P()

_free_axis_units(curve::EnergyInputCurve) = (;
    energy_input_units = get_energy_input_units(curve),
    energy_input_cost_units = get_energy_input_cost_units(curve),
)
_deserialize_curve_field(::Val{:energy_input_units}, raw::AbstractString) =
    _parse_units(raw)
_deserialize_curve_field(::Val{:energy_input_cost_units}, raw::AbstractString) =
    _parse_units(raw)

"Get the fixed energy input cost, or `nothing` if it is time-series-backed"
get_energy_input_cost(cost::EnergyInputCurve) = cost.energy_input_cost
"Get the energy input cost time series key, or `nothing` if it is a fixed value"
get_energy_input_cost_time_series(cost::EnergyInputCurve) =
    cost.energy_input_cost_time_series
"Get the function for the energy input consumed at startup"
get_startup_energy_input_offtake(cost::EnergyInputCurve) = cost.startup_energy_input_offtake
"Get what the curve's input is, an `EnergyInputType`: fuel the device burns or heat it receives"
get_energy_input_type(cost::EnergyInputCurve) = cost.energy_input_type

is_time_series_backed(::TimeSeriesKey) = true
is_time_series_backed(::Union{Nothing, Float64}) = false
"Check if the cost curve is backed by time series data"
is_time_series_backed(cost::ProductionVariableCostCurve) =
    is_time_series_backed(get_value_curve(cost))
# EnergyInputCurve's energy_input_cost and energy_input_cost_time_series are orthogonal fields — check the value
# curve and energy_input_cost_time_series.
is_time_series_backed(cost::EnergyInputCurve) =
    is_time_series_backed(get_value_curve(cost)) ||
    !isnothing(get_energy_input_cost_time_series(cost))

# `get_time_series_key` is intentionally undefined for `EnergyInputCurve`: its value curve and
# `energy_input_cost` are independently time-series-backed, so a single accessor would be
# ambiguous. Callers resolve explicitly via `get_time_series_key(get_value_curve(c))` or
# `get_energy_input_cost_time_series(c)`. These throwing methods shadow the generic TS method above for every
# `EnergyInputCurve` (the second is needed to resolve dispatch ambiguity with that generic
# method when the value curve is TS-backed).
_energy_input_curve_no_ts_key() = throw(
    ArgumentError(
        "get_time_series_key is not defined for EnergyInputCurve; its value curve and energy_input_cost " *
        "are independently time-series-backed — resolve explicitly via " *
        "get_time_series_key(get_value_curve(c)) or get_energy_input_cost_time_series(c)",
    ),
)
get_time_series_key(::EnergyInputCurve) = _energy_input_curve_no_ts_key()
get_time_series_key(::EnergyInputCurve{<:ValueCurve{<:TimeSeriesFunctionData}}) =
    _energy_input_curve_no_ts_key()

# ── Unit conversion ───────────────────────────────────────────────────────────
# These families' y-axes (\$/h, MMBtu/h) have no per-unit base, so `y_ratio` is 1 and only
# x moves. `scale_x` still changes the stored y *data* of an
# `IncrementalCurve`/`AverageRateCurve`: those y-axes are rates per unit of x (\$/MWh), so
# that factor is the chain rule inside `scale_x`, not a y-scaling.

"""
$(TYPEDSIGNATURES)

Convert `curve` to the `to` unit system, returning a curve of the same outer type whose
`U` parameter is `typeof(to)`.

`x_ratio` and `y_ratio` are the ratios between the two bases on each axis:
`x_from = x_ratio * x_to`, likewise for y. They are passed in rather than derived here
because `InfrastructureSystems` has no notion of a component or a base power to derive them
from -- the base arithmetic belongs to the domain package that owns the bases (in the
Sienna stack, `PowerSystems`, which resolves them per component from [`get_x_units`](@ref)
and [`get_y_units`](@ref) and provides the component-aware accessors on top of this). An
axis with no per-unit base, like this family's y-axis, has a ratio of 1.

The `energy_input_cost` of an [`EnergyInputCurve`](@ref) is in currency per unit of energy input
and is left alone. Time-series-backed value curves cannot be rescaled and raise an `ArgumentError`.
"""
convert_power_units(
    curve::CostCurve{T, U},
    to::V,
    x_ratio::Real,
    y_ratio::Real,
) where {T <: ValueCurve, U <: AbstractUnitSystem, V <: AbstractUnitSystem} =
    CostCurve(
        _convert_value_curve(curve, x_ratio, y_ratio),
        to,
        inv(y_ratio) * scale_x(get_vom_cost(curve), x_ratio),
    )

"""
$(TYPEDSIGNATURES)

Convert an [`EnergyInputCurve`](@ref) to the `to` unit system. Only the value curve and
`vom_cost` are rescaled — both are functions of the production quantity on the x-axis.

`energy_input_cost` is currency per unit of energy input, and `startup_energy_input_offtake`
is energy input consumed as a function of *downtime*: its x-axis is a duration and its y-axis
is an energy quantity, so a change of power units touches neither. Both carry over unchanged,
as do a time-series-backed `energy_input_cost_time_series` and the `energy_input_type`.
"""
function convert_power_units(
    curve::EnergyInputCurve{T, U, Y, P},
    to::V,
    x_ratio::Real,
    y_ratio::Real,
) where {T <: ValueCurve, U <: AbstractUnitSystem, Y, P, V <: AbstractUnitSystem}
    # `startup_energy_input_offtake` is energy input vs. downtime — neither axis is in power units.
    value_curve = _convert_value_curve(curve, x_ratio, y_ratio)
    # `energy_input_cost` and `energy_input_cost_time_series` are mutually exclusive, and neither is in
    # power units. Forward both by keyword: the positional constructor takes only the
    # fixed `energy_input_cost`, so a time-series-backed curve would either fail to construct
    # (`energy_input_cost` is `nothing`) or silently lose its cost series.
    return EnergyInputCurve{typeof(value_curve), V, Y, P}(;
        value_curve = value_curve,
        energy_input_cost = get_energy_input_cost(curve),
        energy_input_cost_time_series = get_energy_input_cost_time_series(curve),
        startup_energy_input_offtake = get_startup_energy_input_offtake(curve),
        # `vom_cost` is currency, so the energy input axis's `y_ratio` doesn't apply.
        vom_cost = scale_x(get_vom_cost(curve), x_ratio),
        energy_input_type = get_energy_input_type(curve),
    )
end

# Converting to the unit system a curve is already in is the identity, dispatched rather
# than branched. Written per concrete type to stay unambiguous against the methods above.
convert_power_units(
    curve::CostCurve{T, U},
    ::U,
    ::Real,
    ::Real,
) where {T <: ValueCurve, U <: AbstractUnitSystem} = curve
convert_power_units(
    curve::EnergyInputCurve{T, U},
    ::U,
    ::Real,
    ::Real,
) where {T <: ValueCurve, U <: AbstractUnitSystem} = curve

# ── EnergyInputCurve → CostCurve ─────────────────────────────────────────────────────

_scalar_energy_input_cost(energy_input_cost::Float64) = energy_input_cost
# A time-series-backed cost leaves `energy_input_cost` empty and sets the series field.
_scalar_energy_input_cost(::Nothing) = throw(
    ArgumentError(
        "cannot convert an EnergyInputCurve with a time-series-backed energy_input_cost to a CostCurve; " *
        "resolve the energy input cost for the timestep of interest first",
    ),
)

_check_no_startup_energy_input(startup::LinearCurve) = _check_no_startup_energy_input(
    get_function_data(startup),
)
function _check_no_startup_energy_input(fd::LinearFunctionData)
    (iszero(get_proportional_term(fd)) && iszero(get_constant_term(fd))) || throw(
        ArgumentError(
            "cannot convert an EnergyInputCurve with a nonzero startup_energy_input_offtake to a " *
            "CostCurve: a CostCurve has nowhere to record startup energy input, so the " *
            "startup cost would be silently lost",
        ),
    )
    return
end

"""
$(TYPEDSIGNATURES)

Convert an [`EnergyInputCurve`](@ref) with a scalar `energy_input_cost` into the equivalent
[`CostCurve`](@ref) by multiplying the value curve through by the energy input cost, first
expressed in USD per one `energy_input_units`. The unit system and the (already-in-currency)
`vom_cost` carry over unchanged.
Fuel and heat inputs both have a price, so the result is the same currency cost for either
`energy_input_type`; the input type and `energy_input_units` do not carry over.

Throws an `ArgumentError` if `energy_input_cost` is a [`TimeSeriesKey`](@ref) rather than a
scalar, or if `startup_energy_input_offtake` is nonzero — a `CostCurve` cannot represent it.
"""
function CostCurve(curve::EnergyInputCurve{T, U}) where {T, U}
    price = _scalar_energy_input_cost(get_energy_input_cost(curve))
    per_input_unit = CommodityUnits.USD / get_energy_input_units(curve)
    energy_input_cost = Unitful.ustrip(
        Unitful.uconvert(per_input_unit, price * get_energy_input_cost_units(curve)),
    )
    _check_no_startup_energy_input(get_startup_energy_input_offtake(curve))
    return CostCurve(
        energy_input_cost * get_value_curve(curve),
        U(),
        get_vom_cost(curve),
    )
end

# ── Serialization ─────────────────────────────────────────────────────────────
# Per-field deserializers for the EnergyInputCurve-specific fields, keyed on the serialized
# field name. The generic machinery (serialize, the unit-system marker mapping, and the
# value_curve field) lives in value_curve_with_units.jl, shared with LossCurve.
_deserialize_curve_field(::Val{:vom_cost}, raw) = deserialize(LinearCurve, raw)
_deserialize_curve_field(::Val{:startup_energy_input_offtake}, raw) =
    deserialize(LinearCurve, raw)
_deserialize_curve_field(::Val{:energy_input_cost}, raw) =
    _deserialize_energy_input_cost(raw)
_deserialize_curve_field(::Val{:energy_input_cost_time_series}, raw) =
    _deserialize_energy_input_cost_time_series(raw)
_deserialize_curve_field(::Val{:energy_input_type}, raw::AbstractString) =
    deserialize(EnergyInputType.Value, raw)

_deserialize_energy_input_cost(::Nothing) = nothing
_deserialize_energy_input_cost(raw::Real) = Float64(raw)
_deserialize_energy_input_cost(raw) =
    throw(
        ArgumentError(
            "EnergyInputCurve energy_input_cost must be a number or nothing, got $(typeof(raw))",
        ),
    )

_deserialize_energy_input_cost_time_series(::Nothing) = nothing
# A key is on the wire as its association id and its stored time series type, so
# it rebuilds itself without the catalog that minted it.
_deserialize_energy_input_cost_time_series(raw::AbstractDict) =
    deserialize(TimeSeriesKey, raw)
_deserialize_energy_input_cost_time_series(raw) =
    throw(
        ArgumentError(
            "EnergyInputCurve energy_input_cost_time_series must be a serialized time series key or " *
            "nothing, got $(typeof(raw))",
        ),
    )

# The strategy here is to put all the short stuff on the first line, then break and let the value_curve take more space
function _show_compact(io::IO, ::MIME"text/plain", curve::CostCurve)
    print(
        io,
        "$(nameof(typeof(curve))) with power_units $(get_power_units(curve)), vom_cost $(curve.vom_cost), and value_curve:\n  ",
    )
    vc_printout = sprint(show, "text/plain", curve.value_curve; context = io)  # Capture the value_curve `show` so we can indent it
    print(io, replace(vc_printout, "\n" => "\n  "))
end

function _show_compact(io::IO, ::MIME"text/plain", curve::EnergyInputCurve)
    print(
        io,
        "$(nameof(typeof(curve))) with power_units $(get_power_units(curve)), energy_input_units $(get_energy_input_units(curve)), energy_input_cost $(curve.energy_input_cost), energy_input_cost_units $(get_energy_input_cost_units(curve)), energy_input_cost_time_series $(curve.energy_input_cost_time_series), startup_energy_input_offtake $(curve.startup_energy_input_offtake), vom_cost $(curve.vom_cost), energy_input_type $(curve.energy_input_type), and value_curve:\n  ",
    )
    vc_printout = sprint(show, "text/plain", curve.value_curve; context = io)
    print(io, replace(vc_printout, "\n" => "\n  "))
end
