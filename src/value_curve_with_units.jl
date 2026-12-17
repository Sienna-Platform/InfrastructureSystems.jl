"""
Supertype for curve representations that carry their own units.

Parameterized by a [`ValueCurve`](@ref) type `T`, an [`AbstractUnitSystem`](@ref) type `U`,
and two `Unitful.Units` types `X` and `Y`. `U` is the *basis* the curve is stored on
(natural, component base, or system base). `X` and `Y` say *which quantity* is on each axis
-- power, current, currency per hour -- by naming that quantity's natural unit. They do not
mean the curve is stored in natural units: a curve with `X = MW` on `U = SystemBaseUnit` has
system-base per-unit power on its x-axis. The quantity is what decides how an axis moves
under a change of basis; one whose natural unit has no per-unit base, like \$/h, does not
move at all.

| Family              | `X` (x-axis quantity)        | `Y` (y-axis quantity)           |
|:--------------------|:-----------------------------|:--------------------------------|
| [`CostCurve`](@ref) | power (`MW`)                 | cost rate (`USD/h`)             |
| [`EnergyInputCurve`](@ref) | power (`MW`)                 | energy input rate, free (e.g. `MMBtu/h`) |
| [`LossCurve`](@ref) | free: power (`MW`) or current (`kA`) | power (`MW`)            |

Subtypes are [`ProductionVariableCostCurve`](@ref) (costs) and
[`LossCurve`](@ref) (losses). Methods common to both belong here; methods that
require a `vom_cost` belong on `ProductionVariableCostCurve`.
"""
abstract type ValueCurveWithUnits{
    T <: ValueCurve,
    U <: AbstractUnitSystem,
    X <: Unitful.Units,
    Y <: Unitful.Units,
} end

# Axis units fixed by a family, as type parameters.
const _MW = typeof(Unitful.MW)
const _USD_PER_HOUR = typeof(CommodityUnits.USD / Unitful.hr)

"Get the underlying `ValueCurve` representation of this curve"
get_value_curve(curve::ValueCurveWithUnits) = curve.value_curve
"""
Get the basis the curve is stored on, as an instance of the second type parameter
(e.g. `NaturalUnit()`, `SystemBaseUnit()`, `ComponentBaseUnit()`). It governs every axis
whose natural unit has a per-unit base; see [`get_x_units`](@ref) and
[`get_y_units`](@ref) for what those axes are.
"""
get_power_units(::ValueCurveWithUnits{T, U}) where {T, U} = U()
"Get the natural unit of the quantity on the curve's x-axis (e.g. `u\"MW\"` for power), whatever basis the curve is stored on"
get_x_units(::ValueCurveWithUnits{T, U, X}) where {T, U, X} = X()
"Get the natural unit of the quantity on the curve's y-axis (e.g. `u\"USD/hr\"`), whatever basis the curve is stored on"
get_y_units(::ValueCurveWithUnits{T, U, X, Y}) where {T, U, X, Y} = Y()
"Get the `FunctionData` representation of this curve's `ValueCurve`"
get_function_data(curve::ValueCurveWithUnits) = get_function_data(get_value_curve(curve))
"Get the `initial_input` field of this curve's `ValueCurve` (not defined for input-output data)"
get_initial_input(curve::ValueCurveWithUnits) = get_initial_input(get_value_curve(curve))

"Calculate the convexity of the underlying data"
function is_convex(curve::ValueCurve{T}) where {T <: TimeSeriesFunctionData}
    throw(
        ArgumentError(
            "Convexity is not defined for time-series-backed ValueCurve; use time-series specific analysis instead.",
        ),
    )
end
is_convex(curve::ValueCurveWithUnits) = is_convex(get_value_curve(curve))
"Calculate the concavity of the underlying data"
function is_concave(curve::ValueCurve{T}) where {T <: TimeSeriesFunctionData}
    throw(
        ArgumentError(
            "Concavity is not defined for time-series-backed ValueCurve; use time-series specific analysis instead.",
        ),
    )
end
is_concave(curve::ValueCurveWithUnits) = is_concave(get_value_curve(curve))

"Check if the curve is backed by time series data"
is_time_series_backed(curve::ValueCurveWithUnits) =
    is_time_series_backed(get_value_curve(curve))

"Get the `TimeSeriesKey` from the underlying `ValueCurve` of a time-series-backed curve."
# `EnergyInputCurve` shadows this: it has a second, independently TS-backed field.
get_time_series_key(
    curve::ValueCurveWithUnits{<:ValueCurve{<:TimeSeriesFunctionData}},
) = get_time_series_key(get_value_curve(curve))

"Fallback: throw a clear `ArgumentError` when `get_time_series_key` is called on a non-TS-backed curve."
get_time_series_key(curve::ValueCurveWithUnits) = throw(
    ArgumentError(
        "$(nameof(typeof(curve))) is not time-series-backed; get_time_series_key is undefined",
    ),
)

Base.:(==)(a::T, b::T) where {T <: ValueCurveWithUnits} = double_equals_from_fields(a, b)

Base.isequal(a::T, b::T) where {T <: ValueCurveWithUnits} = isequal_from_fields(a, b)

Base.hash(a::ValueCurveWithUnits, h::UInt) = hash_from_fields(a, h)

# ── Conversion between bases ──────────────────────────────────────────────────

# `f_to(x) = f_from(x_ratio * x) / y_ratio`. For a power-free y-axis `y_ratio` is 1.
_convert_value_curve(curve::ValueCurveWithUnits, x_ratio::Real, y_ratio::Real) =
    inv(y_ratio) * scale_x(get_value_curve(curve), x_ratio)

# ── Serialization ─────────────────────────────────────────────────────────────
# `U` has no corresponding field, so it is serialized under a "power_units" key.

_unit_system_instance(name::AbstractString) = _unit_system_instance(String(name))
function _unit_system_instance(name::String)
    name == "NaturalUnit" && return NaturalUnit()
    name == "SystemBaseUnit" && return SystemBaseUnit()
    name == "ComponentBaseUnit" && return ComponentBaseUnit()
    throw(ArgumentError("$name is not a known AbstractUnitSystem"))
end

function serialize(val::ValueCurveWithUnits)
    data = serialize_struct(val)
    data["power_units"] = string(nameof(typeof(get_power_units(val))))
    for (key, units) in pairs(_free_axis_units(val))
        data[string(key)] = _units_string(units)
    end
    return data
end

# The axis units a family leaves free, keyed by its constructor keyword. Fixed ones are
# implied by the type and not serialized.
_free_axis_units(::ValueCurveWithUnits) = (;)

# The serialized keys a family's keyword constructor requires with no default. They are
# checked first, so a missing key raises an `ArgumentError` that names it.
_required_curve_keys(::Type{<:ValueCurveWithUnits}) = ()

# Plain exponents (`m^3`, not `m³`) so `Unitful.uparse` reads it back.
_units_string(units::Unitful.Units) =
    sprint(show, units; context = :fancy_exponent => false)
_parse_units(raw::AbstractString) = Unitful.uparse(
    replace(raw, " " => "*");
    unit_context = [Unitful, CommodityUnits],
)

# Per-field deserializers, keyed on the serialized field name. A key with no method here
# fails loudly rather than being silently dropped.
_deserialize_curve_field(::Val{:value_curve}, raw::AbstractDict) =
    deserialize(get_type_from_serialization_data(raw), raw)

function deserialize(::Type{T}, data::Dict) where {T <: ValueCurveWithUnits}
    vals = Dict{Symbol, Any}(
        Symbol(k) => _deserialize_curve_field(Val(Symbol(k)), v)
        for (k, v) in data if k != METADATA_KEY && k != "power_units"
    )
    # `T` may carry parameters (`typeof(curve)`, a `CurrentLossCurve` field), which have no
    # keyword constructor; build through the family's and check the result against `T`.
    family = Base.typename(T).wrapper
    for key in _required_curve_keys(family)
        if !haskey(data, key)
            throw(
                ArgumentError(
                    "serialized $family data is missing the required key \"$key\"",
                ),
            )
        end
    end
    curve = family(; vals..., power_units = _unit_system_instance(data["power_units"]))
    return curve::T
end

Base.show(io::IO, m::MIME"text/plain", curve::ValueCurveWithUnits) =
    (get(io, :compact, false)::Bool ? _show_compact : _show_expanded)(io, m, curve)

function _show_expanded(io::IO, ::MIME"text/plain", curve::ValueCurveWithUnits)
    print(io, "$(nameof(typeof(curve))):")
    for field_name in fieldnames(typeof(curve))
        val = getproperty(curve, field_name)
        val_printout =
            replace(sprint(show, "text/plain", val; context = io), "\n" => "\n  ")
        print(io, "\n  $(field_name): $val_printout")
    end
    print(io, "\n  power_units: $(get_power_units(curve))")
    for (key, units) in pairs(_free_axis_units(curve))
        print(io, "\n  $key: $(_units_string(units))")
    end
end
