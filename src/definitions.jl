@scoped_enum(TableFormat, LONG = 0, WIDE = 1,)

"""
What an [`EnergyInputCurve`](@ref) takes in: `FUEL` the device burns, or `HEAT` it receives,
such as a steam turbine fed by a heat recovery steam generator.
"""
@scoped_enum(EnergyInputType, FUEL = 0, HEAT = 1,)
