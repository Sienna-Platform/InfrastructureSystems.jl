# Get all possible isomorphic representations of the given `ValueCurve`
function all_conversions(vc::IS.ValueCurve;
    universe = (IS.InputOutputCurve, IS.IncrementalCurve, IS.AverageRateCurve),
)
    convert_to = filter(!=(nameof(typeof(vc))) ∘ nameof, universe)  # x -> nameof(x) != nameof(typeof(vc))
    result = Set{IS.ValueCurve}(constructor(vc) for constructor in convert_to)
    (vc isa IS.InputOutputCurve{IS.LinearFunctionData}) &&
        push!(result, IS.InputOutputCurve{IS.QuadraticFunctionData}(vc))
    return result
end

@testset "Test ValueCurves" begin
    # IS.InputOutputCurve
    io_quadratic = IS.InputOutputCurve(IS.QuadraticFunctionData(3, 2, 1))
    @test io_quadratic isa IS.InputOutputCurve{IS.QuadraticFunctionData}
    @test IS.get_function_data(io_quadratic) == IS.QuadraticFunctionData(3, 2, 1)
    @test IS.IncrementalCurve(io_quadratic) ==
          IS.IncrementalCurve(IS.LinearFunctionData(6, 2), 1.0)
    @test IS.AverageRateCurve(io_quadratic) ==
          IS.AverageRateCurve(IS.LinearFunctionData(3, 2), 1.0)
    @test zero(io_quadratic) == IS.InputOutputCurve(IS.LinearFunctionData(0, 0))
    @test zero(IS.InputOutputCurve) == IS.InputOutputCurve(IS.LinearFunctionData(0, 0))
    @test IS.is_cost_alias(io_quadratic) == IS.is_cost_alias(typeof(io_quadratic)) == true
    @test repr(io_quadratic) == sprint(show, io_quadratic) ==
          "QuadraticCurve(3.0, 2.0, 1.0)"
    @test sprint(show, "text/plain", io_quadratic) ==
          "QuadraticCurve (a type of InfrastructureSystems.InputOutputCurve) where function is: f(x) = 3.0 x^2 + 2.0 x + 1.0"

    io_linear = IS.InputOutputCurve(IS.LinearFunctionData(2, 1))
    @test io_linear isa IS.InputOutputCurve{IS.LinearFunctionData}
    @test IS.get_function_data(io_linear) == IS.LinearFunctionData(2, 1)
    @test IS.InputOutputCurve{IS.QuadraticFunctionData}(io_linear) ==
          IS.InputOutputCurve(IS.QuadraticFunctionData(0, 2, 1))
    @test IS.IncrementalCurve(io_linear) ==
          IS.IncrementalCurve(IS.LinearFunctionData(0, 2), 1.0)
    @test IS.AverageRateCurve(io_linear) ==
          IS.AverageRateCurve(IS.LinearFunctionData(0, 2), 1.0)
    @test IS.is_cost_alias(io_linear) == IS.is_cost_alias(typeof(io_linear)) == true
    @test repr(io_linear) == sprint(show, io_linear) ==
          "LinearCurve(2.0, 1.0)"
    @test sprint(show, "text/plain", io_linear) ==
          "LinearCurve (a type of InfrastructureSystems.InputOutputCurve) where function is: f(x) = 2.0 x + 1.0"

    io_piecewise = IS.InputOutputCurve(IS.PiecewiseLinearData([(1, 6), (3, 9), (5, 13)]))
    @test io_piecewise isa IS.InputOutputCurve{IS.PiecewiseLinearData}
    @test IS.get_function_data(io_piecewise) ==
          IS.PiecewiseLinearData([(1, 6), (3, 9), (5, 13)])
    @test IS.IncrementalCurve(io_piecewise) ==
          IS.IncrementalCurve(IS.PiecewiseStepData([1, 3, 5], [1.5, 2]), 6.0)
    @test IS.AverageRateCurve(io_piecewise) ==
          IS.AverageRateCurve(IS.PiecewiseStepData([1, 3, 5], [3, 2.6]), 6.0)
    @test IS.is_cost_alias(io_piecewise) == IS.is_cost_alias(typeof(io_piecewise)) == true
    @test repr(io_piecewise) == sprint(show, io_piecewise) ==
          "PiecewisePointCurve([(x = 1.0, y = 6.0), (x = 3.0, y = 9.0), (x = 5.0, y = 13.0)])"
    @test sprint(show, "text/plain", io_piecewise) ==
          "PiecewisePointCurve (a type of InfrastructureSystems.InputOutputCurve) where function is: piecewise linear y = f(x) connecting points:\n  (x = 1.0, y = 6.0)\n  (x = 3.0, y = 9.0)\n  (x = 5.0, y = 13.0)"

    # IS.IncrementalCurve
    inc_linear = IS.IncrementalCurve(IS.LinearFunctionData(6, 2), 1.0)
    inc_linear_no_initial = IS.IncrementalCurve(IS.LinearFunctionData(6, 2), nothing)
    @test inc_linear isa IS.IncrementalCurve{IS.LinearFunctionData}
    @test inc_linear_no_initial isa IS.IncrementalCurve{IS.LinearFunctionData}
    @test IS.get_function_data(inc_linear) == IS.LinearFunctionData(6, 2)
    @test IS.get_initial_input(inc_linear) == 1
    @test IS.InputOutputCurve(inc_linear) ==
          IS.InputOutputCurve(IS.QuadraticFunctionData(3, 2, 1))
    @test IS.InputOutputCurve(IS.IncrementalCurve(IS.LinearFunctionData(0, 2), 1.0)) ==
          IS.InputOutputCurve(IS.LinearFunctionData(2, 1))
    @test IS.AverageRateCurve(inc_linear) ==
          IS.AverageRateCurve(IS.LinearFunctionData(3, 2), 1.0)
    @test_throws ArgumentError IS.InputOutputCurve(inc_linear_no_initial)
    @test_throws ArgumentError IS.AverageRateCurve(inc_linear_no_initial)
    @test zero(inc_linear) == IS.IncrementalCurve(IS.LinearFunctionData(0, 0), 0.0)
    @test zero(IS.IncrementalCurve) == IS.IncrementalCurve(IS.LinearFunctionData(0, 0), 0.0)
    @test IS.is_cost_alias(inc_linear) == IS.is_cost_alias(typeof(inc_linear)) == false
    @test repr(inc_linear) == sprint(show, inc_linear) ==
          "InfrastructureSystems.IncrementalCurve{InfrastructureSystems.LinearFunctionData}(InfrastructureSystems.LinearFunctionData(6.0, 2.0), 1.0, nothing)"
    @test sprint(show, "text/plain", inc_linear) ==
          "IncrementalCurve where initial value is 1.0, derivative function f is: f(x) = 6.0 x + 2.0"

    inc_piecewise = IS.IncrementalCurve(IS.PiecewiseStepData([1, 3, 5], [1.5, 2]), 6.0)
    inc_piecewise_no_initial =
        IS.IncrementalCurve(IS.PiecewiseStepData([1, 3, 5], [1.5, 2]), nothing)
    @test inc_piecewise isa IS.IncrementalCurve{IS.PiecewiseStepData}
    @test inc_piecewise_no_initial isa IS.IncrementalCurve{IS.PiecewiseStepData}
    @test IS.get_function_data(inc_piecewise) == IS.PiecewiseStepData([1, 3, 5], [1.5, 2])
    @test IS.get_initial_input(inc_piecewise) == 6
    @test IS.InputOutputCurve(inc_piecewise) ==
          IS.InputOutputCurve(IS.PiecewiseLinearData([(1, 6), (3, 9), (5, 13)]))
    @test IS.AverageRateCurve(inc_piecewise) ==
          IS.AverageRateCurve(IS.PiecewiseStepData([1, 3, 5], [3, 2.6]), 6.0)
    @test_throws ArgumentError IS.InputOutputCurve(inc_piecewise_no_initial)
    @test_throws ArgumentError IS.AverageRateCurve(inc_piecewise_no_initial)
    @test IS.is_cost_alias(inc_piecewise) == IS.is_cost_alias(typeof(inc_piecewise)) ==
          true
    @test repr(inc_piecewise) == sprint(show, inc_piecewise) ==
          "PiecewiseIncrementalCurve(6.0, [1.0, 3.0, 5.0], [1.5, 2.0])"
    @test sprint(show, "text/plain", inc_piecewise) ==
          "PiecewiseIncrementalCurve where initial value is 6.0, derivative function f is: f(x) =\n  1.5 for x in [1.0, 3.0)\n  2.0 for x in [3.0, 5.0)"

    # IS.AverageRateCurve
    ar_linear = IS.AverageRateCurve(IS.LinearFunctionData(3, 2), 1.0)
    ar_linear_no_initial = IS.AverageRateCurve(IS.LinearFunctionData(3, 2), nothing)
    @test ar_linear isa IS.AverageRateCurve{IS.LinearFunctionData}
    @test ar_linear_no_initial isa IS.AverageRateCurve{IS.LinearFunctionData}
    @test IS.get_function_data(ar_linear) == IS.LinearFunctionData(3, 2)
    @test IS.get_initial_input(ar_linear) == 1
    @test IS.InputOutputCurve(ar_linear) ==
          IS.InputOutputCurve(IS.QuadraticFunctionData(3, 2, 1))
    @test IS.InputOutputCurve(IS.AverageRateCurve(IS.LinearFunctionData(0, 2), 1.0)) ==
          IS.InputOutputCurve(IS.LinearFunctionData(2, 1))
    @test IS.IncrementalCurve(ar_linear) ==
          IS.IncrementalCurve(IS.LinearFunctionData(6, 2), 1.0)
    @test_throws ArgumentError IS.InputOutputCurve(ar_linear_no_initial)
    @test_throws ArgumentError IS.IncrementalCurve(ar_linear_no_initial)
    @test zero(ar_linear) == IS.AverageRateCurve(IS.LinearFunctionData(0, 0), 0.0)
    @test zero(IS.AverageRateCurve) == IS.AverageRateCurve(IS.LinearFunctionData(0, 0), 0.0)
    @test IS.is_cost_alias(ar_linear) == IS.is_cost_alias(typeof(ar_linear)) == false
    @test repr(ar_linear) == sprint(show, ar_linear) ==
          "InfrastructureSystems.AverageRateCurve{InfrastructureSystems.LinearFunctionData}(InfrastructureSystems.LinearFunctionData(3.0, 2.0), 1.0, nothing)"
    @test sprint(show, "text/plain", ar_linear) ==
          "AverageRateCurve where initial value is 1.0, average rate function f is: f(x) = 3.0 x + 2.0"

    ar_piecewise = IS.AverageRateCurve(IS.PiecewiseStepData([1, 3, 5], [3, 2.6]), 6.0)
    ar_piecewise_no_initial =
        IS.AverageRateCurve(IS.PiecewiseStepData([1, 3, 5], [3, 2.6]), nothing)
    @test ar_piecewise isa IS.AverageRateCurve{IS.PiecewiseStepData}
    @test ar_piecewise_no_initial isa IS.AverageRateCurve{IS.PiecewiseStepData}
    @test IS.get_function_data(ar_piecewise) == IS.PiecewiseStepData([1, 3, 5], [3, 2.6])
    @test IS.get_initial_input(ar_piecewise) == 6
    @test IS.InputOutputCurve(ar_piecewise) ==
          IS.InputOutputCurve(IS.PiecewiseLinearData([(1, 6), (3, 9), (5, 13)]))
    @test IS.IncrementalCurve(ar_piecewise) ==
          IS.IncrementalCurve(IS.PiecewiseStepData([1, 3, 5], [1.5, 2]), 6.0)
    @test_throws ArgumentError IS.InputOutputCurve(ar_piecewise_no_initial)
    @test_throws ArgumentError IS.IncrementalCurve(ar_piecewise_no_initial)
    @test IS.is_cost_alias(ar_piecewise) == IS.is_cost_alias(typeof(ar_piecewise)) == true
    @test repr(ar_piecewise) == sprint(show, ar_piecewise) ==
          "PiecewiseAverageCurve(6.0, [1.0, 3.0, 5.0], [3.0, 2.6])"
    @test sprint(show, "text/plain", ar_piecewise) ==
          "PiecewiseAverageCurve where initial value is 6.0, average rate function f is: f(x) =\n  3.0 for x in [1.0, 3.0)\n  2.6 for x in [3.0, 5.0)"

    # Serialization round trip
    curves_by_type = [  # typeof() gives parameterized types
        (io_quadratic, IS.InputOutputCurve),
        (io_linear, IS.InputOutputCurve),
        (io_piecewise, IS.InputOutputCurve),
        (inc_linear, IS.IncrementalCurve),
        (inc_piecewise, IS.IncrementalCurve),
        (ar_linear, IS.AverageRateCurve),
        (ar_piecewise, IS.AverageRateCurve),
        (inc_linear_no_initial, IS.IncrementalCurve),
        (inc_piecewise_no_initial, IS.IncrementalCurve),
        (ar_linear_no_initial, IS.AverageRateCurve),
        (ar_piecewise_no_initial, IS.AverageRateCurve),
    ]
    for (curve, curve_type) in curves_by_type
        @test IS.serialize(curve) isa AbstractDict
        @test IS.deserialize(curve_type, IS.serialize(curve)) == curve
    end

    @test zero(IS.ValueCurve) == IS.InputOutputCurve(IS.LinearFunctionData(0, 0))
end

@testset "Test ValueCurve type conversion constructors" begin
    @test IS.InputOutputCurve(IS.QuadraticFunctionData(3, 2, 1), 1) ==
          IS.InputOutputCurve(IS.QuadraticFunctionData(3, 2, 1), 1.0)
    @test IS.IncrementalCurve(IS.LinearFunctionData(6, 2), 1) ==
          IS.IncrementalCurve(IS.LinearFunctionData(6, 2), 1.0)
    @test IS.AverageRateCurve(IS.LinearFunctionData(3, 2), 1) ==
          IS.AverageRateCurve(IS.LinearFunctionData(3, 2), 1.0)
end

@testset "Test cost aliases" begin
    lc = IS.LinearCurve(3.0, 5.0)
    @test lc == IS.InputOutputCurve(IS.LinearFunctionData(3.0, 5.0))
    @test IS.LinearCurve(3.0) == IS.InputOutputCurve(IS.LinearFunctionData(3.0, 0.0))
    @test IS.get_proportional_term(lc) == 3.0
    @test IS.get_constant_term(lc) == 5.0

    qc = IS.QuadraticCurve(1.0, 2.0, 18.0)
    @test qc == IS.InputOutputCurve(IS.QuadraticFunctionData(1.0, 2.0, 18.0))
    @test IS.get_quadratic_term(qc) == 1.0
    @test IS.get_proportional_term(qc) == 2.0
    @test IS.get_constant_term(qc) == 18.0

    ppc = IS.PiecewisePointCurve([(1.0, 20.0), (2.0, 24.0), (3.0, 30.0)])
    @test ppc ==
          IS.InputOutputCurve(
        IS.PiecewiseLinearData([(1.0, 20.0), (2.0, 24.0), (3.0, 30.0)]),
    )
    @test IS.get_points(ppc) ==
          [(x = 1.0, y = 20.0), (x = 2.0, y = 24.0), (x = 3.0, y = 30.0)]
    @test IS.get_x_coords(ppc) == [1.0, 2.0, 3.0]
    @test IS.get_y_coords(ppc) == [20.0, 24.0, 30.0]
    @test IS.get_slopes(ppc) == [4.0, 6.0]

    pic = IS.PiecewiseIncrementalCurve(20.0, [1.0, 2.0, 3.0], [4.0, 6.0])
    @test pic ==
          IS.IncrementalCurve(IS.PiecewiseStepData([1.0, 2.0, 3.0], [4.0, 6.0]), 20.0)
    @test IS.get_x_coords(pic) == [1.0, 2.0, 3.0]
    @test IS.get_slopes(pic) == [4.0, 6.0]

    pac = IS.PiecewiseAverageCurve(20.0, [1.0, 2.0, 3.0], [12.0, 10.0])
    @test pac ==
          IS.AverageRateCurve(IS.PiecewiseStepData([1.0, 2.0, 3.0], [12.0, 10.0]), 20.0)
    @test IS.get_x_coords(pac) == [1.0, 2.0, 3.0]
    @test IS.get_average_rates(pac) == [12.0, 10.0]

    # Make sure the aliases get registered properly
    @test sprint(show, "text/plain", IS.QuadraticCurve) ==
          "QuadraticCurve (alias for InfrastructureSystems.InputOutputCurve{InfrastructureSystems.QuadraticFunctionData})"
end

@testset "Test input_at_zero" begin
    iaz = 1234.5
    pwinc_without_iaz =
        IS.IncrementalCurve(IS.PiecewiseStepData([1, 3, 5], [1.5, 2]), 6.0, nothing)
    pwinc_with_iaz =
        IS.IncrementalCurve(IS.PiecewiseStepData([1, 3, 5], [1.5, 2]), 6.0, iaz)
    all_without_iaz = [
        IS.InputOutputCurve(IS.QuadraticFunctionData(3, 2, 1), nothing),
        IS.InputOutputCurve(IS.LinearFunctionData(2, 1), nothing),
        IS.InputOutputCurve(IS.PiecewiseLinearData([(1, 6), (3, 9), (5, 13)]), nothing),
        IS.IncrementalCurve(IS.LinearFunctionData(6, 2), 1.0, nothing),
        pwinc_without_iaz,
        IS.AverageRateCurve(IS.LinearFunctionData(3, 2), 1.0, nothing),
        IS.AverageRateCurve(IS.PiecewiseStepData([1, 3, 5], [3, 2.6]), 6.0, nothing),
    ]
    all_with_iaz = [
        IS.InputOutputCurve(IS.QuadraticFunctionData(3, 2, 1), iaz),
        IS.InputOutputCurve(IS.LinearFunctionData(2, 1), iaz),
        IS.InputOutputCurve(IS.PiecewiseLinearData([(1, 6), (3, 9), (5, 13)]), iaz),
        IS.IncrementalCurve(IS.LinearFunctionData(6, 2), 1.0, iaz),
        pwinc_with_iaz,
        IS.AverageRateCurve(IS.LinearFunctionData(3, 2), 1.0, iaz),
        IS.AverageRateCurve(IS.PiecewiseStepData([1, 3, 5], [3, 2.6]), 6.0, iaz),
    ]

    # Alias constructors
    @test IS.PiecewiseIncrementalCurve(1234.5, 6.0, [1.0, 3.0, 5.0], [1.5, 2.0]) ==
          pwinc_with_iaz

    # Getters and printouts
    for (without_iaz, with_iaz) in zip(all_without_iaz, all_with_iaz)
        @test IS.get_input_at_zero(without_iaz) === nothing
        @test IS.get_input_at_zero(with_iaz) == iaz
        @test occursin(string(iaz), repr(with_iaz))
        @test sprint(show, with_iaz) == repr(with_iaz)
        @test occursin(string(iaz), sprint(show, "text/plain", with_iaz))
    end

    @test repr(pwinc_with_iaz) == sprint(show, pwinc_with_iaz) ==
          "PiecewiseIncrementalCurve(1234.5, 6.0, [1.0, 3.0, 5.0], [1.5, 2.0])"
    @test sprint(show, "text/plain", pwinc_with_iaz) ==
          "PiecewiseIncrementalCurve where value at zero is 1234.5, initial value is 6.0, derivative function f is: f(x) =\n  1.5 for x in [1.0, 3.0)\n  2.0 for x in [3.0, 5.0)"

    # Preserved under conversion
    for without_iaz in Iterators.flatten(all_conversions.(all_without_iaz))
        @test IS.get_input_at_zero(without_iaz) === nothing
    end
    for with_iaz in Iterators.flatten(all_conversions.(all_with_iaz))
        @test IS.get_input_at_zero(with_iaz) == iaz
    end
end

@testset "Test IS.CostCurve and IS.EnergyInputCurve" begin
    cc = IS.CostCurve(IS.InputOutputCurve(IS.QuadraticFunctionData(1, 2, 3)))
    fc = IS.EnergyInputCurve(
        IS.InputOutputCurve(IS.QuadraticFunctionData(1, 2, 3)),
        IS.CommodityUnits.MMBtu,
        4.0, IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL)
    # TODO also test fuel curves with time series

    @test IS.get_value_curve(cc) == IS.InputOutputCurve(IS.QuadraticFunctionData(1, 2, 3))
    @test IS.get_value_curve(fc) == IS.InputOutputCurve(IS.QuadraticFunctionData(1, 2, 3))
    @test IS.get_energy_input_cost(fc) == 4

    @test IS.serialize(cc) isa AbstractDict
    @test IS.serialize(fc) isa AbstractDict
    @test IS.deserialize(IS.CostCurve, IS.serialize(cc)) == cc
    @test IS.deserialize(IS.EnergyInputCurve, IS.serialize(fc)) == fc

    # EnergyInputCurve whose energy_input_cost is a TimeSeriesKey must round-trip to the
    # concrete key subtype (regression: previously dispatched on the abstract
    # `TimeSeriesKey` and crashed in `fieldnames`).
    sys, (fuel_key,) = create_forecast_key_fixture("fuel_price")
    fc_ts = IS.EnergyInputCurve(
        IS.InputOutputCurve(IS.QuadraticFunctionData(1, 2, 3)), IS.CommodityUnits.MMBtu,
        fuel_key, IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu,
        IS.EnergyInputType.FUEL)
    @test IS.serialize(fc_ts)["energy_input_cost_time_series"] == IS.serialize(fuel_key)
    fc_ts_rt = IS.deserialize(IS.EnergyInputCurve, IS.serialize(fc_ts))
    @test IS.compare_values(fc_ts_rt, fc_ts)

    @test zero(cc) == IS.CostCurve(IS.InputOutputCurve(IS.LinearFunctionData(0.0, 0.0)))
    @test zero(IS.CostCurve) ==
          IS.CostCurve(IS.InputOutputCurve(IS.LinearFunctionData(0.0, 0.0)))
    @test zero(fc) ==
          IS.EnergyInputCurve(
        IS.InputOutputCurve(IS.LinearFunctionData(0.0, 0.0)),
        IS.CommodityUnits.MMBtu,
        0.0, IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL)
    # No fuel unit to pick for a zero built from the bare type
    @test_throws MethodError zero(IS.EnergyInputCurve)

    # repr and sprint(show, ...) must agree; the type parameter may or may not
    # be module-qualified depending on what's in scope, so check key content.
    @test repr(cc) == sprint(show, cc)
    @test occursin("CostCurve", repr(cc))
    @test occursin("QuadraticCurve(1.0, 2.0, 3.0)", repr(cc))
    @test occursin("LinearCurve(0.0, 0.0)", repr(cc))
    @test repr(fc) == sprint(show, fc)
    @test occursin("EnergyInputCurve", repr(fc))
    @test occursin("QuadraticCurve(1.0, 2.0, 3.0)", repr(fc))
    @test occursin("4.0", repr(fc))
    @test sprint(show, "text/plain", cc) ==
          sprint(show, "text/plain", cc; context = :compact => false) ==
          "CostCurve:\n  value_curve: QuadraticCurve (a type of InfrastructureSystems.InputOutputCurve) where function is: f(x) = 1.0 x^2 + 2.0 x + 3.0\n  vom_cost: LinearCurve (a type of InfrastructureSystems.InputOutputCurve) where function is: f(x) = 0.0 x + 0.0\n  power_units: NU"
    @test sprint(show, "text/plain", fc) ==
          sprint(show, "text/plain", fc; context = :compact => false) ==
          "EnergyInputCurve:\n  value_curve: QuadraticCurve (a type of InfrastructureSystems.InputOutputCurve) where function is: f(x) = 1.0 x^2 + 2.0 x + 3.0\n  energy_input_cost: 4.0\n  energy_input_cost_time_series: nothing\n  startup_energy_input_offtake: LinearCurve (a type of InfrastructureSystems.InputOutputCurve) where function is: f(x) = 0.0 x + 0.0\n  vom_cost: LinearCurve (a type of InfrastructureSystems.InputOutputCurve) where function is: f(x) = 0.0 x + 0.0\n  energy_input_type: EnergyInputType.FUEL = 0\n  power_units: NU\n  energy_input_units: MMBtu\n  energy_input_cost_units: USD MMBtu^-1"
    @test sprint(show, "text/plain", cc; context = :compact => true) ==
          "CostCurve with power_units NU, vom_cost LinearCurve(0.0, 0.0), and value_curve:\n  QuadraticCurve (a type of InfrastructureSystems.InputOutputCurve) where function is: f(x) = 1.0 x^2 + 2.0 x + 3.0"
    @test sprint(show, "text/plain", fc; context = :compact => true) ==
          "EnergyInputCurve with power_units NU, energy_input_units MMBtu, energy_input_cost 4.0, energy_input_cost_units USD MMBtu^-1, energy_input_cost_time_series nothing, startup_energy_input_offtake LinearCurve(0.0, 0.0), vom_cost LinearCurve(0.0, 0.0), energy_input_type FUEL, and value_curve:\n  QuadraticCurve (a type of InfrastructureSystems.InputOutputCurve) where function is: f(x) = 1.0 x^2 + 2.0 x + 3.0"
    # macOS prints fancy exponents by default; units still print as plain `^-1`.
    withenv("UNITFUL_FANCY_EXPONENTS" => "true") do
        @test occursin(
            "energy_input_cost_units: USD MMBtu^-1",
            sprint(show, "text/plain", fc),
        )
        @test occursin(
            "energy_input_cost_units USD MMBtu^-1",
            sprint(show, "text/plain", fc; context = :compact => true),
        )
    end

    @test IS.get_power_units(cc) == IS.NaturalUnit()
    @test IS.get_power_units(fc) == IS.NaturalUnit()
    @test IS.get_power_units(
        IS.CostCurve(zero(IS.InputOutputCurve), IS.SystemBaseUnit()),
    ) == IS.SystemBaseUnit()
    @test IS.get_power_units(
        IS.EnergyInputCurve(
            zero(IS.InputOutputCurve),
            IS.ComponentBaseUnit(),
            IS.CommodityUnits.MMBtu,
            1.0, IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL),
    ) == IS.ComponentBaseUnit()

    @test IS.get_vom_cost(cc) == IS.LinearCurve(0.0)
    @test IS.get_vom_cost(fc) == IS.LinearCurve(0.0)
    @test IS.get_vom_cost(
        IS.CostCurve(zero(IS.InputOutputCurve), IS.LinearCurve(1.0, 2.0)),
    ) ==
          IS.LinearCurve(1.0, 2.0)
    @test IS.get_vom_cost(
        IS.EnergyInputCurve(
            zero(IS.InputOutputCurve), IS.NU, IS.CommodityUnits.MMBtu,
            1.0, IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu,
            IS.LinearCurve(10.0, 7.0),
            IS.LinearCurve(3.0, 4.0), IS.EnergyInputType.FUEL),
    ) ==
          IS.LinearCurve(3.0, 4.0)
    @test IS.get_startup_energy_input_offtake(
        IS.EnergyInputCurve(
            zero(IS.InputOutputCurve), IS.NU, IS.CommodityUnits.MMBtu,
            1.0, IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu,
            IS.LinearCurve(10.0, 7.0),
            IS.LinearCurve(3.0, 4.0), IS.EnergyInputType.FUEL),
    ) ==
          IS.LinearCurve(10.0, 7.0)
end

@testset "is_time_series_backed for CostCurve and EnergyInputCurve" begin
    # A key names one stored series, so its element type is fixed: a
    # `TimeSeriesFunctionData{T}` can only wrap a key of `T` values.
    quad_key = IS.TimeSeriesKey{IS.Deterministic{IS.QuadraticFunctionData}}(1)
    # A fuel cost varies as a plain scalar over time, not as function data.
    forecast_key = IS.TimeSeriesKey{IS.Deterministic{Float64}}(1)

    # Scalar dispatches
    @test IS.is_time_series_backed(forecast_key) == true
    @test IS.is_time_series_backed(nothing) == false

    static_vc = IS.InputOutputCurve(IS.QuadraticFunctionData(1, 2, 3))
    ts_vc = IS.TimeSeriesInputOutputCurve(IS.TimeSeriesQuadraticFunctionData(quad_key))

    # CostCurve: only time-series-backed when its value curve is
    @test IS.is_time_series_backed(IS.CostCurve(static_vc)) == false
    @test IS.is_time_series_backed(IS.CostCurve(ts_vc)) == true

    # EnergyInputCurve 2x2: energy_input_cost ∈ {Float64, TimeSeriesKey} × value_curve ∈ {static, time-varying}
    @test IS.is_time_series_backed(
        IS.EnergyInputCurve(
            static_vc,
            IS.CommodityUnits.MMBtu,
            4.0,
            IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL,
        ),
    ) ==
          false
    @test IS.is_time_series_backed(
        IS.EnergyInputCurve(
            ts_vc,
            IS.CommodityUnits.MMBtu,
            4.0,
            IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL,
        ),
    ) ==
          true
    @test IS.is_time_series_backed(
        IS.EnergyInputCurve(
            static_vc,
            IS.CommodityUnits.MMBtu,
            forecast_key,
            IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL,
        ),
    ) == true
    @test IS.is_time_series_backed(
        IS.EnergyInputCurve(
            ts_vc,
            IS.CommodityUnits.MMBtu,
            forecast_key,
            IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL,
        ),
    ) == true

    # CostCurve with TS value curve → returns the value-curve key
    @test IS.get_time_series_key(IS.CostCurve(ts_vc)) ===
          IS.get_time_series_key(ts_vc)

    # get_time_series_key is intentionally undefined for EnergyInputCurve (its value curve and
    # energy_input_cost are independently TS-backed). Callers resolve explicitly via
    # get_time_series_key(get_value_curve(c)) or get_energy_input_cost(c); the accessor itself
    # throws an ArgumentError for every EnergyInputCurve combination.
    @test_throws ArgumentError IS.get_time_series_key(
        IS.EnergyInputCurve(
            ts_vc,
            IS.CommodityUnits.MMBtu,
            4.0,
            IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL,
        ),
    )
    @test_throws ArgumentError IS.get_time_series_key(
        IS.EnergyInputCurve(
            static_vc,
            IS.CommodityUnits.MMBtu,
            forecast_key,
            IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL,
        ),
    )
    @test_throws ArgumentError IS.get_time_series_key(
        IS.EnergyInputCurve(
            ts_vc,
            IS.CommodityUnits.MMBtu,
            forecast_key,
            IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL,
        ),
    )
end

@testset "get_time_series_key fallback for non-TS-backed curves (PVC-E)" begin
    # Previously CostCurve gave a bare MethodError; now a clear ArgumentError
    @test_throws ArgumentError IS.get_time_series_key(IS.CostCurve(IS.LinearCurve(5.0)))
    # EnergyInputCurve static value_curve + Float64 energy_input_cost — previously also a MethodError
    @test_throws ArgumentError IS.get_time_series_key(
        IS.EnergyInputCurve(
            IS.LinearCurve(5.0),
            IS.CommodityUnits.MMBtu,
            4.0,
            IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL,
        ),
    )
end

@testset "EnergyInputCurve energy_input_cost / energy_input_cost_time_series are mutually exclusive" begin
    vc = IS.InputOutputCurve(IS.QuadraticFunctionData(1.0, 2.0, 3.0))
    sys, (key,) = create_forecast_key_fixture("fuel_price")

    # Float form
    fc_float = IS.EnergyInputCurve(
        vc,
        IS.CommodityUnits.MMBtu,
        3.0,
        IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL,
    )
    @test IS.get_energy_input_cost(fc_float) == 3.0
    @test IS.get_energy_input_cost_time_series(fc_float) === nothing
    @test IS.is_time_series_backed(fc_float) == false

    # Time-series form
    fc_ts = IS.EnergyInputCurve(
        vc,
        IS.CommodityUnits.MMBtu,
        key,
        IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL,
    )
    @test IS.get_energy_input_cost(fc_ts) === nothing
    @test IS.get_energy_input_cost_time_series(fc_ts) == key
    @test IS.is_time_series_backed(fc_ts) == true

    # Both set: rejected by the inner constructor
    @test_throws ArgumentError IS.EnergyInputCurve(;
        energy_input_units = IS.CommodityUnits.MMBtu,
        energy_input_cost_units = IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu,
        value_curve = vc,
        energy_input_cost = 3.0,
        energy_input_cost_time_series = key,
    )

    # A scalar field takes a closed union of concrete key types, so it is stored
    # inline rather than boxed. A key naming anything the field cannot resolve to
    # one Float64 per timestep is refused where it is set, with a message that
    # says what the field is for — not where it would be read.
    for wrong in (
        IS.TimeSeriesKey{IS.Probabilistic{Float64}}(1),
        IS.TimeSeriesKey{IS.SingleTimeSeries{Float32}}(1),
        IS.TimeSeriesKey{IS.SingleTimeSeries{IS.PiecewiseStepData}}(1),
    )
        err = try
            IS.EnergyInputCurve(
                vc,
                IS.CommodityUnits.MMBtu,
                wrong,
                IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL,
            )
            nothing
        catch e
            e
        end
        @test err isa ArgumentError
        @test occursin("scalar time series field", sprint(showerror, err))
    end
    @test isconcretetype(typeof(IS.get_energy_input_cost_time_series(fc_ts)))

    # Neither set: rejected by the inner constructor
    @test_throws ArgumentError IS.EnergyInputCurve(;
        energy_input_units = IS.CommodityUnits.MMBtu,
        energy_input_cost_units = IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu,
        value_curve = vc,
    )

    # Serialization round-trip of the float form
    @test IS.deserialize(IS.EnergyInputCurve, IS.serialize(fc_float)) == fc_float

    # The key-form round trip resolves the serialized association id against the store
    # that minted it.
    fc_ts_rt = IS.deserialize(IS.EnergyInputCurve, IS.serialize(fc_ts))
    @test IS.compare_values(fc_ts_rt, fc_ts)
end

@testset "Test prohibited FunctionData types" begin
    # Incremental and Average Rate curves only support
    # linear and piecewise step function data.
    q_fd = IS.QuadraticFunctionData(1, 2, 3)
    pwl_fd = IS.PiecewiseLinearData([(x = 0.0, y = 1.0), (x = 1.0, y = 2.0)])
    @test_throws MethodError IS.IncrementalCurve(q_fd, 0.0)
    @test_throws MethodError IS.AverageRateCurve(q_fd, 0.0)
    @test_throws MethodError IS.IncrementalCurve(pwl_fd, 0.0)
    @test_throws MethodError IS.AverageRateCurve(pwl_fd, 0.0)
end

@testset "CostCurve/EnergyInputCurve serialize round-trip all unit systems" begin
    vc = IS.InputOutputCurve(IS.QuadraticFunctionData(1.0, 2.0, 3.0))
    for U in (IS.NaturalUnit(), IS.SystemBaseUnit(), IS.ComponentBaseUnit())
        cc = IS.CostCurve(vc, U)
        cc_rt = IS.deserialize(IS.CostCurve, IS.serialize(cc))
        @test cc_rt == cc
        @test IS.get_power_units(cc_rt) == U

        fc = IS.EnergyInputCurve(
            vc,
            U,
            IS.CommodityUnits.MMBtu,
            5.0,
            IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL,
        )
        fc_rt = IS.deserialize(IS.EnergyInputCurve, IS.serialize(fc))
        @test fc_rt == fc
        @test IS.get_power_units(fc_rt) == U
    end
end

@testset "EnergyInputCurve energy_input_type" begin
    vc = IS.InputOutputCurve(IS.LinearFunctionData(7.0, 1.0))
    mmbtu = IS.CommodityUnits.MMBtu
    @test IS.get_energy_input_type(
        IS.EnergyInputCurve(
            vc,
            mmbtu,
            3.0,
            IS.CommodityUnits.USD / mmbtu,
            IS.EnergyInputType.FUEL,
        ),
    ) ==
          IS.EnergyInputType.FUEL
    heat = IS.EnergyInputCurve(;
        value_curve = vc,
        power_units = IS.SystemBaseUnit(),
        energy_input_units = mmbtu,
        energy_input_cost_units = IS.CommodityUnits.USD / mmbtu,
        energy_input_cost = 0.0,
        energy_input_type = IS.EnergyInputType.HEAT,
    )
    @test IS.get_energy_input_type(heat) == IS.EnergyInputType.HEAT
    @test IS.EnergyInputCurve(
        vc,
        IS.SystemBaseUnit(),
        mmbtu,
        0.0, IS.CommodityUnits.USD / mmbtu,
        IS.LinearCurve(0.0),
        IS.LinearCurve(0.0),
        IS.EnergyInputType.HEAT) == heat
    @test heat != IS.EnergyInputCurve(
        vc,
        IS.SystemBaseUnit(),
        mmbtu,
        0.0,
        IS.CommodityUnits.USD / mmbtu, IS.EnergyInputType.FUEL,
    )

    data = IS.serialize(heat)
    @test data["energy_input_type"] == "HEAT"
    @test IS.deserialize(IS.EnergyInputCurve, data) == heat
    # The schema defaults energy_input_type to FUEL, so a document without the key reads as fuel.
    delete!(data, "energy_input_type")
    @test IS.get_energy_input_type(IS.deserialize(IS.EnergyInputCurve, data)) ==
          IS.EnergyInputType.FUEL
    @test_throws ArgumentError IS.deserialize(
        IS.EnergyInputCurve,
        merge(IS.serialize(heat), Dict("energy_input_type" => "STEAM")),
    )

    # Every positional form must state energy_input_type, or HEAT would reset to FUEL.
    @test_throws MethodError IS.EnergyInputCurve(vc, mmbtu, 3.0,
        IS.CommodityUnits.USD / mmbtu)
    @test_throws MethodError IS.EnergyInputCurve(vc, IS.SystemBaseUnit(), mmbtu, 3.0,
        IS.CommodityUnits.USD / mmbtu)
    @test_throws MethodError IS.EnergyInputCurve(
        IS.get_value_curve(heat), IS.SystemBaseUnit(), mmbtu, 5.0,
        IS.get_energy_input_cost_units(heat), IS.get_startup_energy_input_offtake(heat),
        IS.get_vom_cost(heat))
    @test_throws MethodError IS.EnergyInputCurve(
        IS.get_value_curve(heat), mmbtu, 5.0,
        IS.get_energy_input_cost_units(heat), IS.get_startup_energy_input_offtake(heat),
        IS.get_vom_cost(heat))

    @test IS.get_energy_input_type(zero(heat)) == IS.EnergyInputType.HEAT
    rebuilt = IS.with_energy_input_cost(heat, 7.0)
    @test IS.get_energy_input_type(rebuilt) == IS.EnergyInputType.HEAT
    @test IS.get_energy_input_cost(rebuilt) == 7.0
    @test IS.get_value_curve(rebuilt) == IS.get_value_curve(heat)
    @test IS.get_energy_input_cost_units(rebuilt) == IS.get_energy_input_cost_units(heat)
    converted = IS.convert_power_units(heat, IS.NaturalUnit(), 100.0, 1.0)
    @test IS.get_energy_input_type(converted) == IS.EnergyInputType.HEAT
end

@testset "unit-system string decode" begin
    @test IS._unit_system_instance("SystemBaseUnit") == IS.SystemBaseUnit()
    @test IS._unit_system_instance("ComponentBaseUnit") == IS.ComponentBaseUnit()
    @test IS._unit_system_instance("NaturalUnit") == IS.NaturalUnit()
    @test_throws ArgumentError IS._unit_system_instance("bogus")
    # Legacy IS3 `UnitSystem` enum value-names are no longer accepted.
    @test_throws ArgumentError IS._unit_system_instance("SYSTEM_BASE")
    @test_throws ArgumentError IS._unit_system_instance("NATURAL_UNITS")
end

@testset "zero preserves unit system (PVC-002)" begin
    vc = IS.InputOutputCurve(IS.LinearFunctionData(1.0, 1.0))
    # Full 6-combo matrix: 3 unit systems × {CostCurve, EnergyInputCurve}
    for U in (IS.NaturalUnit(), IS.SystemBaseUnit(), IS.ComponentBaseUnit())
        c = IS.CostCurve(vc, U)
        @test IS.get_power_units(zero(c)) == U
        f = IS.EnergyInputCurve(
            vc,
            U,
            IS.CommodityUnits.MMBtu,
            3.0,
            IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL,
        )
        @test IS.get_power_units(zero(f)) == U
    end
    # Type-form behavior unchanged: always NaturalUnit
    @test IS.get_power_units(zero(IS.CostCurve)) == IS.NaturalUnit()
    # zero keeps the fuel unit too
    @test IS.get_energy_input_units(
        zero(
            IS.EnergyInputCurve(
                vc,
                IS.CommodityUnits.MMBtu,
                3.0,
                IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL,
            ),
        ),
    ) ==
          IS.CommodityUnits.MMBtu
end

@testset "hash distinguishes unit systems and curve types" begin
    vc = IS.InputOutputCurve(IS.LinearFunctionData(1.0, 1.0))
    # The unit system lives in a type parameter, not a field, so a field-only hash
    # would collide across unit systems
    curves = [
        IS.CostCurve(vc, U)
        for U in (IS.NaturalUnit(), IS.SystemBaseUnit(), IS.ComponentBaseUnit())
    ]
    @test length(unique(hash.(curves))) == length(curves)
    # Same unit system still satisfies the isequal => hash contract, including the
    # NaN case where isequal and == deliberately diverge
    for fd in (IS.LinearFunctionData(1.0, 1.0), IS.LinearFunctionData(NaN, 1.0))
        a = IS.CostCurve(IS.InputOutputCurve(fd), IS.SystemBaseUnit())
        b = IS.CostCurve(IS.InputOutputCurve(fd), IS.SystemBaseUnit())
        @test isequal(a, b)
        @test hash(a) == hash(b)
    end
    # Distinct types with identical fields must not collide either
    @test hash(IS.CostCurve(vc, IS.NaturalUnit())) !=
          hash(
        IS.EnergyInputCurve(
            vc,
            IS.CommodityUnits.MMBtu,
            1.0,
            IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL,
        ),
    )
    @test hash(IS.IncrementalCurve(IS.LinearFunctionData(1.0, 1.0), 1.0)) !=
          hash(IS.AverageRateCurve(IS.LinearFunctionData(1.0, 1.0), 1.0))
end

@testset "Test IS.LossCurve" begin
    vc = IS.InputOutputCurve(IS.QuadraticFunctionData(1.0, 2.0, 3.0))
    lc = IS.LossCurve(vc, IS.NaturalUnit())

    @test lc isa IS.LossCurve{IS.QuadraticCurve, IS.NaturalUnit}
    @test IS.get_value_curve(lc) == vc
    @test IS.get_function_data(lc) == IS.QuadraticFunctionData(1.0, 2.0, 3.0)
    @test IS.get_power_units(lc) == IS.NaturalUnit()
    # macOS prints fancy exponents by default; the compact display still prints plain `^2`.
    lc_exp = IS.LossCurve(vc, IS.NaturalUnit(), Unitful.u"m^2")
    withenv("UNITFUL_FANCY_EXPONENTS" => "true") do
        @test occursin(
            "x_units m^2,",
            sprint(show, "text/plain", lc_exp; context = :compact => true),
        )
    end
    @test lc == IS.LossCurve(vc, IS.NaturalUnit())
    @test isequal(lc, IS.LossCurve(vc, IS.NaturalUnit()))
    @test hash(lc) == hash(IS.LossCurve(vc, IS.NaturalUnit()))

    # `power_units` is a type parameter, so curves that differ only in units are distinct
    @test IS.LossCurve(vc, IS.SystemBaseUnit()) != lc

    @test IS.LossCurve(vc, IS.SystemBaseUnit()) ==
          IS.LossCurve(; value_curve = vc, power_units = IS.SystemBaseUnit())

    @test sprint(show, "text/plain", lc) ==
          "LossCurve:\n  value_curve: QuadraticCurve (a type of InfrastructureSystems.InputOutputCurve) where function is: f(x) = 1.0 x^2 + 2.0 x + 3.0\n  power_units: NU\n  x_units: MW"
    @test sprint(show, "text/plain", lc; context = :compact => true) ==
          "LossCurve with power_units NU, x_units MW, and value_curve:\n  QuadraticCurve (a type of InfrastructureSystems.InputOutputCurve) where function is: f(x) = 1.0 x^2 + 2.0 x + 3.0"
end

@testset "LossCurve requires explicit power_units" begin
    # An unstated base is the ambiguity the type exists to remove, so there is no default
    # and no `zero(::Type{LossCurve})` to smuggle one in.
    vc = IS.InputOutputCurve(IS.LinearFunctionData(1.0, 1.0))
    @test_throws MethodError IS.LossCurve(vc)
    @test_throws Union{MethodError, UndefKeywordError} IS.LossCurve(; value_curve = vc)
    @test_throws MethodError zero(IS.LossCurve)
    # ...but a curve that already has a base can hand it to its own zero
    for U in (IS.NaturalUnit(), IS.SystemBaseUnit(), IS.ComponentBaseUnit())
        @test IS.get_power_units(zero(IS.LossCurve(vc, U))) == U
    end
end

@testset "LossCurve serialize round-trip all unit systems" begin
    vc = IS.InputOutputCurve(IS.LinearFunctionData(1.5, 0.25))
    for U in (IS.NaturalUnit(), IS.SystemBaseUnit(), IS.ComponentBaseUnit())
        lc = IS.LossCurve(vc, U)
        data = IS.serialize(lc)
        @test data["power_units"] == string(nameof(typeof(U)))
        lc_rt = IS.deserialize(IS.LossCurve, data)
        @test lc_rt == lc
        @test IS.get_power_units(lc_rt) == U
    end
end

@testset "HeatLossCurve" begin
    MMBtu, GJ = IS.CommodityUnits.MMBtu, Unitful.GJ
    vc = IS.LinearCurve(0.5, 15.0)
    hl = IS.HeatLossCurve(vc, IS.NU, MMBtu)
    @test (IS.get_x_units(hl), IS.get_y_units(hl)) == (Unitful.MW, MMBtu / Unitful.hr)
    @test IS.get_energy_input_units(hl) == MMBtu
    @test hl == IS.HeatLossCurve(; value_curve = vc, power_units = IS.NU,
        energy_input_units = MMBtu)
    @test hl != IS.HeatLossCurve(vc, IS.NU, GJ)
    @test IS.serialize(hl)["energy_input_units"] == "MMBtu"
    for U in (IS.NU, IS.CU, IS.SU), units in (MMBtu, GJ)
        c = IS.HeatLossCurve(vc, U, units)
        @test IS.deserialize(IS.HeatLossCurve, IS.serialize(c)) == c
        @test IS.deserialize(typeof(c), IS.serialize(c)) == c
    end
    # Lost heat is energy, so a fuel volume or a power is refused
    @test_throws r"energy" IS.HeatLossCurve(vc, IS.NU, Unitful.L)
    @test_throws r"energy" IS.HeatLossCurve(vc, IS.NU, Unitful.MW)
    @test_throws UndefKeywordError IS.HeatLossCurve(; value_curve = vc, power_units = IS.NU)
    # A change of base moves the power axis only: heat has no per-unit base
    rebased = IS.convert_power_units(hl, IS.SU, 0.5, 1.0)
    @test IS.get_power_units(rebased) == IS.SU
    @test IS.get_energy_input_units(rebased) == MMBtu
    @test IS.get_proportional_term(IS.get_function_data(rebased)) == 0.25
    @test IS.get_constant_term(IS.get_function_data(rebased)) == 15.0
    @test IS.convert_power_units(hl, IS.NU, 0.5, 1.0) === hl
    @test zero(hl) == IS.HeatLossCurve(zero(IS.ValueCurve), IS.NU, MMBtu)
    @test sprint(show, "text/plain", hl; context = :compact => true) ==
          "HeatLossCurve with power_units NU, energy_input_units MMBtu, and value_curve:\n  " *
          sprint(show, "text/plain", vc; context = :compact => true)
end

@testset "axis units" begin
    vc = IS.LinearCurve(1.0, 1.0)
    MW, kA, MMBtu = Unitful.MW, Unitful.kA, IS.CommodityUnits.MMBtu
    cc = IS.CostCurve(vc, IS.NU)
    @test IS.get_x_units(cc) == MW
    @test IS.get_y_units(cc) == IS.CommodityUnits.USD / Unitful.hr
    fc = IS.EnergyInputCurve(
        vc,
        IS.NU,
        MMBtu,
        1.0,
        IS.CommodityUnits.USD / MMBtu,
        IS.EnergyInputType.FUEL,
    )
    @test IS.get_x_units(fc) == MW
    @test IS.get_y_units(fc) == MMBtu / Unitful.hr
    @test IS.get_energy_input_units(fc) == MMBtu
    # The loss is power; what drives it defaults to power flow
    lc = IS.LossCurve(vc, IS.NU)
    @test (IS.get_x_units(lc), IS.get_y_units(lc)) == (MW, MW)
    lc_i = IS.LossCurve(vc, IS.NU, kA)
    @test (IS.get_x_units(lc_i), IS.get_y_units(lc_i)) == (kA, MW)
    @test lc_i == IS.LossCurve(; value_curve = vc, power_units = IS.NU, x_units = kA)
    # The axes are type parameters, so curves differing only in them are distinct
    @test lc_i != lc
    @test hash(lc_i) != hash(lc)
    @test IS.EnergyInputCurve(
        vc,
        IS.NU,
        Unitful.GJ,
        1.0,
        IS.CommodityUnits.USD / Unitful.GJ, IS.EnergyInputType.FUEL,
    ) != fc
    # ...but still `isa` the family and its `Any*` alias
    @test lc_i isa IS.LossCurve{IS.LinearCurve, IS.NaturalUnit}
    @test lc_i isa IS.AnyLossCurve{IS.LinearCurve}
    # The fuel unit names a quantity; any Unitful unit works, and round-trips
    for fuel in (MMBtu, Unitful.GJ, Unitful.L, Unitful.m^3)
        f = IS.EnergyInputCurve(
            vc,
            IS.NU,
            fuel,
            1.0,
            IS.CommodityUnits.USD / fuel,
            IS.EnergyInputType.FUEL,
        )
        @test IS.deserialize(IS.EnergyInputCurve, IS.serialize(f)) == f
    end
    @test IS.serialize(lc_i)["x_units"] == "kA"
    @test IS.deserialize(IS.LossCurve, IS.serialize(lc_i)) == lc_i
    # A parameterized target type, as from `typeof` or a field type, works too
    for c in (cc, fc, lc_i)
        @test IS.deserialize(typeof(c), IS.serialize(c)) == c
    end
    @test IS.deserialize(IS.CurrentLossCurve{IS.LinearCurve}, IS.serialize(lc_i)) == lc_i
    @test_throws TypeError IS.deserialize(
        IS.CurrentLossCurve{IS.LinearCurve},
        IS.serialize(lc),
    )
    # An unstated fuel unit is ambiguous
    @test_throws UndefKeywordError IS.EnergyInputCurve(;
        value_curve = vc,
        energy_input_cost = 1.0,
    )
    # Axis units derived from an argument's value still infer to a concrete type
    @inferred IS.EnergyInputCurve(
        vc,
        IS.NU,
        MMBtu,
        1.0,
        IS.CommodityUnits.USD / MMBtu,
        IS.EnergyInputType.FUEL,
    )
    @inferred IS.LossCurve(vc, IS.NU, kA)
end

# `PowerSystems` derives the axis ratios per component; these tests spell them out.
# `x_U = P / base_U` gives `x_from = (base_to / base_from) * x_to`. A MW y-axis shares the
# x ratio; a currency or fuel y-axis has none.
_x_base(::IS.NaturalUnit, _, _) = 1.0
_x_base(::IS.SystemBaseUnit, sb, _) = sb
_x_base(::IS.ComponentBaseUnit, _, db) = db

function _convert(curve, to, sb, db)
    x_ratio = _x_base(to, sb, db) / _x_base(IS.get_power_units(curve), sb, db)
    y_ratio = IS.get_y_units(curve) == Unitful.MW ? x_ratio : 1.0
    return IS.convert_power_units(curve, to, x_ratio, y_ratio)
end

@testset "LossCurve convert_power_units" begin
    sys_base, dev_base = 100.0, 50.0

    # y = 0.05 x + 2.0: 5% marginal loss plus 2 MW of fixed loss.
    lc = IS.LossCurve(IS.LinearCurve(0.05, 2.0), IS.NaturalUnit())

    su = _convert(lc, IS.SystemBaseUnit(), sys_base, dev_base)
    @test su isa IS.LossCurve{IS.LinearCurve, IS.SystemBaseUnit, typeof(Unitful.MW)}
    # Both axes are power, so the proportional term is dimensionless and does not move;
    # only the constant term, which is a bare power, rescales.
    @test IS.get_function_data(su) == IS.LinearFunctionData(0.05, 2.0 / sys_base)

    du = _convert(lc, IS.ComponentBaseUnit(), sys_base, dev_base)
    @test IS.get_function_data(du) == IS.LinearFunctionData(0.05, 2.0 / dev_base)

    # SU <-> CU directly, and every round trip
    @test _convert(su, IS.ComponentBaseUnit(), sys_base, dev_base) == du
    for U in (IS.NaturalUnit(), IS.SystemBaseUnit(), IS.ComponentBaseUnit()),
        V in (IS.NaturalUnit(), IS.SystemBaseUnit(), IS.ComponentBaseUnit())

        start = _convert(lc, U, sys_base, dev_base)
        there = _convert(start, V, sys_base, dev_base)
        @test _convert(there, U, sys_base, dev_base) == start
    end

    # Converting to the base the curve already carries is the identity, not a rebuild
    @test _convert(lc, IS.NaturalUnit(), sys_base, dev_base) === lc

    # The converted curve agrees pointwise with the original: the same physical loss,
    # read off in the new base.
    f = IS.get_value_curve(lc)
    f_su = IS.get_value_curve(su)
    for x_mw in (0.0, 10.0, 55.0, 100.0)
        @test f_su(x_mw / sys_base) ≈ f(x_mw) / sys_base
    end

    # A quadratic loss curve: the quadratic term picks up one net power of the base.
    qc = IS.LossCurve(IS.QuadraticCurve(0.01, 0.05, 2.0), IS.NaturalUnit())
    q_su = _convert(qc, IS.SystemBaseUnit(), sys_base, dev_base)
    @test IS.get_function_data(q_su) ==
          IS.QuadraticFunctionData(0.01 * sys_base, 0.05, 2.0 / sys_base)

    # A piecewise loss curve: breakpoints are power and move; segment slopes do not.
    pw = IS.LossCurve(
        IS.PiecewiseIncrementalCurve(0.0, [0.0, 50.0, 100.0], [0.03, 0.06]),
        IS.NaturalUnit(),
    )
    pw_su = _convert(pw, IS.SystemBaseUnit(), sys_base, dev_base)
    fd = IS.get_function_data(pw_su)
    @test IS.get_x_coords(fd) == [0.0, 0.5, 1.0]
    @test IS.get_y_coords(fd) == [0.03, 0.06]
    @test IS.get_initial_input(pw_su) == 0.0

    # Time-series-backed curves have no data to rescale
    forecast_key = IS.TimeSeriesKey{IS.Deterministic{IS.LinearFunctionData}}(1)
    ts_vc = IS.TimeSeriesInputOutputCurve(IS.TimeSeriesLinearFunctionData(forecast_key))
    @test_throws ArgumentError _convert(
        IS.LossCurve(ts_vc, IS.NaturalUnit()), IS.SystemBaseUnit(), sys_base, dev_base)
end

@testset "LossCurve convert_power_units, current x-axis" begin
    # loss(I) = 0.01 I^2 + 0.05 I + 2.0 MW, I in kA. On a 100 MVA, 10 kV base one per-unit
    # of current is 10 kA, so the two axes have different ratios between NU and SU.
    s_base, v_base = 100.0, 10.0
    i_base = s_base / v_base
    lc = IS.LossCurve(IS.QuadraticCurve(0.01, 0.05, 2.0), IS.NU, Unitful.kA)
    su = IS.convert_power_units(lc, IS.SU, i_base, s_base)
    @test IS.get_x_units(su) == Unitful.kA
    fd = IS.get_function_data(su)
    @test IS.get_quadratic_term(fd) ≈ 0.01 * i_base^2 / s_base
    @test IS.get_proportional_term(fd) ≈ 0.05 * i_base / s_base
    @test IS.get_constant_term(fd) ≈ 2.0 / s_base
    # Same physical loss at the same physical current
    for i_ka in (0.0, 1.0, 7.5)
        @test IS.get_value_curve(su)(i_ka / i_base) ≈ IS.get_value_curve(lc)(i_ka) / s_base
    end
    back = IS.get_function_data(IS.convert_power_units(su, IS.NU, 1 / i_base, 1 / s_base))
    @test IS.get_quadratic_term(back) ≈ 0.01
    @test IS.get_proportional_term(back) ≈ 0.05
    @test IS.get_constant_term(back) ≈ 2.0
end

@testset "convert_power_units resolves at compile time" begin
    # The design requirement: every family converts with the same two multiplies, so
    # nothing is branched on at run time and the arithmetic never calls `^`.
    sys_base, dev_base = 100.0, 50.0
    curves = (
        IS.LossCurve(IS.LinearCurve(0.05, 2.0), IS.NaturalUnit()),
        IS.LossCurve(IS.QuadraticCurve(0.01, 0.05, 2.0), IS.NaturalUnit()),
        IS.CostCurve(IS.LinearCurve(30.0, 100.0), IS.NaturalUnit()),
        IS.EnergyInputCurve(
            IS.LinearCurve(10.0, 5.0),
            IS.NaturalUnit(),
            IS.CommodityUnits.MMBtu,
            2.5, IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu,
            IS.EnergyInputType.FUEL),
        IS.LossCurve(IS.LinearCurve(0.05, 2.0), IS.NaturalUnit(), Unitful.kA),
    )
    for curve in curves
        T = typeof(curve)
        # Fully inferred, to a concrete type carrying the target unit system
        @test isconcretetype(
            Base.promote_op(
                IS.convert_power_units, T, IS.SystemBaseUnit, Float64, Float64),
        )
        @test (@inferred IS.convert_power_units(
            curve, IS.SystemBaseUnit(), 2.0, 1.0,
        )) isa Union{IS.LossCurve, IS.ProductionVariableCostCurve}

        # No runtime power call and no dynamic dispatch survive optimization
        src, _ = only(
            code_typed(
                IS.convert_power_units, (T, IS.SystemBaseUnit, Float64, Float64);
                optimize = true,
            ),
        )
        ir = string(src.code)
        @test !occursin("power_by_squaring", ir)
        @test !occursin("jl_apply_generic", ir)
    end
end

@testset "EnergyInputCurve deserialize garbage energy_input_cost (PVC-003)" begin
    fc_example = IS.EnergyInputCurve(
        IS.InputOutputCurve(IS.LinearFunctionData(1.0, 0.0)),
        IS.CommodityUnits.MMBtu,
        2.5, IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL)
    bad_dict = merge(IS.serialize(fc_example), Dict("energy_input_cost" => "oops"))
    @test_throws ArgumentError IS.deserialize(IS.EnergyInputCurve, bad_dict)
end

@testset "Test InputOutputCurve evaluation" begin
    io_quadratic = IS.InputOutputCurve(IS.QuadraticFunctionData(1, 2, 3))
    @test io_quadratic(0.0) == 3.0
    @test io_quadratic(1.0) == 6.0
    @test io_quadratic(2.0) == 11.0

    io_linear = IS.InputOutputCurve(IS.LinearFunctionData(3, 2))
    @test io_linear(0.0) == 2.0
    @test io_linear(1.0) == 5.0
    @test io_linear(2.0) == 8.0

    pwl = IS.PiecewiseLinearData([(x = 1, y = 3), (x = 3, y = 7), (x = 5, y = 11)])
    io_piecewise = IS.InputOutputCurve(pwl)
    @test io_piecewise(1.0) == 3.0
    @test io_piecewise(3.0) == 7.0
    @test io_piecewise(5.0) == 11.0
end

# Helpers for the scaling / unit-conversion testsets below. `FunctionData` has no
# `isapprox`, so compare the defining terms elementwise.
_fd_terms(fd::IS.LinearFunctionData) =
    [IS.get_proportional_term(fd), IS.get_constant_term(fd)]
_fd_terms(fd::IS.QuadraticFunctionData) =
    [IS.get_quadratic_term(fd), IS.get_proportional_term(fd), IS.get_constant_term(fd)]
_fd_terms(fd::Union{IS.PiecewiseLinearData, IS.PiecewiseStepData}) =
    vcat(IS.get_x_coords(fd), IS.get_y_coords(fd))

fd_approx(a::T, b::T) where {T <: IS.FunctionData} =
    all(isapprox.(_fd_terms(a), _fd_terms(b)))
fd_approx(::IS.FunctionData, ::IS.FunctionData) = false  # differing shapes never match

function ts_input_output_curve()
    key = IS.TimeSeriesKey{IS.Deterministic{IS.QuadraticFunctionData}}(1)
    return IS.TimeSeriesInputOutputCurve(IS.TimeSeriesQuadraticFunctionData(key))
end

@testset "ValueCurve scaling (scale_x, scale_y)" begin
    ratio = 4.0
    # scale_x is defined on the input-output function a curve represents, so it must
    # commute with conversion to InputOutputCurve for every representation.
    for curve in (
        IS.IncrementalCurve(IS.LinearFunctionData(4, 6), 4.0),
        IS.AverageRateCurve(IS.LinearFunctionData(2, 3), 4.0),
        IS.IncrementalCurve(IS.PiecewiseStepData([1, 2, 4], [10, 20]), 5.0),
        IS.AverageRateCurve(IS.PiecewiseStepData([1, 2, 4], [10, 20]), 5.0),
    )
        via_scale = IS.InputOutputCurve(IS.scale_x(curve, ratio))
        via_convert = IS.scale_x(IS.InputOutputCurve(curve), ratio)
        @test fd_approx(IS.get_function_data(via_scale), IS.get_function_data(via_convert))
    end

    # An InputOutputCurve evaluates as f(c * x)
    io = IS.InputOutputCurve(IS.QuadraticFunctionData(2, 3, 4))
    io_scaled = IS.scale_x(io, ratio)
    for x in (0.5, 1.0, 2.0)
        @test io_scaled(x) ≈ io(ratio * x)
    end
    @test IS.scale_x(io, 1.0) == io

    # Piecewise input-output data keeps its y-coordinates; only x moves
    pw_io = IS.InputOutputCurve(IS.PiecewiseLinearData([(1, 1), (3, 5), (5, 10)]))
    pw_io_scaled = IS.scale_x(pw_io, ratio)
    @test IS.get_x_coords(IS.get_function_data(pw_io_scaled)) ≈ [0.25, 0.75, 1.25]
    @test IS.get_y_coords(IS.get_function_data(pw_io_scaled)) ==
          IS.get_y_coords(IS.get_function_data(pw_io))

    # Vertical scaling also scales initial_input and input_at_zero, and skips `nothing`
    inc = IS.IncrementalCurve(IS.LinearFunctionData(4, 6), 4.0, 2.0)
    inc_scaled = 3.0 * inc
    @test IS.get_initial_input(inc_scaled) == 12.0
    @test IS.get_input_at_zero(inc_scaled) == 6.0
    @test IS.get_function_data(inc_scaled) == 3.0 * IS.get_function_data(inc)
    @test inc * 3.0 == inc_scaled
    @test IS.scale_y(inc, 3.0) == inc_scaled
    @test IS.get_input_at_zero(2.0 * IS.InputOutputCurve(IS.LinearFunctionData(1, 1))) ===
          nothing
    @test IS.get_initial_input(
        2.0 * IS.IncrementalCurve(IS.LinearFunctionData(1, 1),
            nothing),
    ) === nothing

    # Time-series-backed curves have no data to scale
    ts_vc = ts_input_output_curve()
    @test_throws ArgumentError IS.scale_x(ts_vc, 2.0)
    @test_throws ArgumentError 2.0 * ts_vc
end

@testset "convert_power_units for CostCurve and EnergyInputCurve" begin
    sb, db = 100.0, 50.0
    # The cost of producing a given *physical* quantity must not change with the units
    # it is expressed in: x_NU MW == x_NU/sb system-base pu == x_NU/db component-base pu.
    denominators = Dict(IS.NU => 1.0, IS.SU => sb, IS.CU => db)

    cc = IS.CostCurve(IS.QuadraticCurve(2.0, 3.0, 4.0), IS.NU, IS.LinearCurve(7.0, 1.0))
    for to in (IS.NU, IS.SU, IS.CU)
        converted = _convert(cc, to, sb, db)
        @test converted isa IS.CostCurve
        @test IS.get_power_units(converted) == to
        for mw in (10.0, 55.0)
            x = mw / denominators[to]
            @test IS.get_value_curve(converted)(x) ≈ IS.get_value_curve(cc)(mw)
            @test IS.get_vom_cost(converted)(x) ≈ IS.get_vom_cost(cc)(mw)
        end
    end

    # Round trips through every intermediate unit system return the original curve
    for mid in (IS.NU, IS.SU, IS.CU)
        there = _convert(cc, mid, sb, db)
        back = _convert(there, IS.NU, sb, db)
        @test fd_approx(IS.get_function_data(back), IS.get_function_data(cc))
        @test IS.get_vom_cost(back) == IS.get_vom_cost(cc)
    end

    # Converting to the unit system a curve already carries is the identity
    @test _convert(cc, IS.NU, sb, db) === cc
    cc_su = IS.CostCurve(IS.LinearCurve(5.0), IS.SU)
    @test _convert(cc_su, IS.SU, sb, db) === cc_su

    # Piecewise and incremental representations convert too
    pw = IS.CostCurve(
        IS.PiecewiseIncrementalCurve(1.0, [1.0, 2.0, 4.0], [10.0, 20.0]),
        IS.NU,
    )
    pw_su = _convert(pw, IS.SU, sb, db)
    @test IS.get_x_coords(IS.get_function_data(pw_su)) ≈ [0.01, 0.02, 0.04]
    @test IS.get_y_coords(IS.get_function_data(pw_su)) ≈ [1000.0, 2000.0]
    @test IS.get_initial_input(pw_su) == IS.get_initial_input(pw)

    # EnergyInputCurve: energy_input_cost is currency per unit of fuel and is unit-system agnostic
    fc = IS.EnergyInputCurve(
        IS.QuadraticCurve(2.0, 3.0, 4.0),
        IS.NU, IS.CommodityUnits.MMBtu,
        12.5, IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu,
        IS.LinearCurve(3.0),
        IS.LinearCurve(7.0), IS.EnergyInputType.FUEL)
    fc_su = _convert(fc, IS.SU, sb, db)
    @test fc_su isa IS.EnergyInputCurve
    @test IS.get_power_units(fc_su) == IS.SU
    @test IS.get_energy_input_cost(fc_su) == 12.5
    for mw in (10.0, 55.0)
        @test IS.get_value_curve(fc_su)(mw / sb) ≈ IS.get_value_curve(fc)(mw)
        @test IS.get_vom_cost(fc_su)(mw / sb) ≈ IS.get_vom_cost(fc)(mw)
    end
    # startup_energy_input_offtake is fuel consumed as a function of downtime: its x-axis is a
    # duration and its y-axis a fuel quantity, so a change of power units must not touch
    # it. Guards against it being swept up with the power-indexed fields.
    @test IS.get_startup_energy_input_offtake(fc_su) ==
          IS.get_startup_energy_input_offtake(fc)
    for to in (IS.NU, IS.SU, IS.CU)
        @test IS.get_startup_energy_input_offtake(_convert(fc, to, sb, db)) ==
              IS.get_startup_energy_input_offtake(fc)
    end
    @test _convert(fc, IS.NU, sb, db) === fc

    # A time-series-backed energy_input_cost is fine (it carries no power units); a
    # time-series-backed value curve is not
    fc_ts_cost = IS.EnergyInputCurve(
        IS.LinearCurve(5.0),
        IS.NU, IS.CommodityUnits.MMBtu,
        # `energy_input_cost_time_series` is a scalar field -- one Float64 per timestep -- so it
        # takes a Float64-element key, unlike the function-data keys the value curves use.
        IS.TimeSeriesKey{IS.Deterministic{Float64}}(1),
        IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL)
    @test IS.get_power_units(_convert(fc_ts_cost, IS.SU, sb, db)) == IS.SU
    @test_throws ArgumentError _convert(
        IS.CostCurve(ts_input_output_curve(), IS.NU), IS.SU, sb, db,
    )
end

@testset "CostCurve from EnergyInputCurve" begin
    # Multiplying through by a scalar fuel cost gives the equivalent CostCurve
    fc =
        IS.EnergyInputCurve(IS.QuadraticCurve(2.0, 3.0, 4.0), IS.NU,
            IS.CommodityUnits.MMBtu, 12.5, IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu,
            IS.LinearCurve(0.0),
            IS.LinearCurve(7.0), IS.EnergyInputType.FUEL)
    cc = IS.CostCurve(fc)
    @test cc isa IS.CostCurve
    @test IS.get_power_units(cc) == IS.NU
    for mw in (10.0, 55.0)
        @test IS.get_value_curve(cc)(mw) ≈ 12.5 * IS.get_value_curve(fc)(mw)
    end
    # vom_cost is already in currency, so it carries over untouched
    @test IS.get_vom_cost(cc) == IS.get_vom_cost(fc)

    # A priced heat input converts like fuel; only the input type is dropped
    heat = IS.EnergyInputCurve(IS.QuadraticCurve(2.0, 3.0, 4.0), IS.NU,
        IS.CommodityUnits.MMBtu, 12.5, IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu,
        IS.LinearCurve(0.0), IS.LinearCurve(7.0),
        IS.EnergyInputType.HEAT)
    @test IS.CostCurve(heat) == cc

    # The unit system is preserved
    for units in (IS.NU, IS.SU, IS.CU)
        @test IS.get_power_units(
            IS.CostCurve(
                IS.EnergyInputCurve(
                    IS.LinearCurve(5.0),
                    units,
                    IS.CommodityUnits.MMBtu,
                    2.0, IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu,
                    IS.EnergyInputType.FUEL),
            ),
        ) == units
    end

    # Incremental representation: initial_input scales with the rest of the curve
    inc = IS.EnergyInputCurve(
        IS.PiecewiseIncrementalCurve(1.0, [1.0, 2.0, 4.0], [10.0, 20.0]),
        IS.NU, IS.CommodityUnits.MMBtu, 3.0,
        IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL)
    inc_cc = IS.CostCurve(inc)
    @test IS.get_initial_input(inc_cc) == 3.0
    @test IS.get_y_coords(IS.get_function_data(inc_cc)) == [30.0, 60.0]

    # Nonzero startup_energy_input_offtake cannot be represented and must not vanish silently
    @test_throws ArgumentError IS.CostCurve(
        IS.EnergyInputCurve(IS.LinearCurve(5.0), IS.NU, IS.CommodityUnits.MMBtu, 2.0,
            IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu,
            IS.LinearCurve(1.0),
            IS.LinearCurve(0.0), IS.EnergyInputType.FUEL),
    )
    @test_throws ArgumentError IS.CostCurve(
        IS.EnergyInputCurve(IS.LinearCurve(5.0), IS.NU, IS.CommodityUnits.MMBtu, 2.0,
            IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu,
            IS.LinearCurve(0.0, 1.0),
            IS.LinearCurve(0.0), IS.EnergyInputType.FUEL),
    )

    # A time-series-backed energy input cost is not a scalar
    ts_cost_curve = IS.EnergyInputCurve(
        IS.LinearCurve(5.0),
        IS.NU, IS.CommodityUnits.MMBtu,
        IS.TimeSeriesKey{IS.Deterministic{Float64}}(1),
        IS.CommodityUnits.USD / IS.CommodityUnits.MMBtu, IS.EnergyInputType.FUEL)
    @test_throws r"time-series-backed energy_input_cost" IS.CostCurve(ts_cost_curve)
end

@testset "EnergyInputCurve price unit" begin
    USD, MMBtu, GJ = IS.CommodityUnits.USD, IS.CommodityUnits.MMBtu, Unitful.GJ
    vc = IS.LinearCurve(9.5)
    c = IS.EnergyInputCurve(vc, MMBtu, 4.2, USD / GJ, IS.EnergyInputType.FUEL)
    @test IS.get_energy_input_cost_units(c) == USD / GJ
    @test IS.get_energy_input_units(c) == MMBtu
    @test c == IS.EnergyInputCurve(;
        value_curve = vc,
        power_units = IS.NU,
        energy_input_units = MMBtu,
        energy_input_cost = 4.2,
        energy_input_cost_units = USD / GJ,
    )
    @test c != IS.EnergyInputCurve(vc, MMBtu, 4.2, USD / MMBtu, IS.EnergyInputType.FUEL)
    # Required, with no default.
    @test_throws UndefKeywordError IS.EnergyInputCurve(;
        value_curve = vc,
        power_units = IS.NU,
        energy_input_units = MMBtu,
        energy_input_cost = 4.2,
    )
    # Currency per a unit of the energy input's dimension.
    @test IS.get_energy_input_cost_units(
        IS.EnergyInputCurve(
            vc,
            MMBtu,
            30.0,
            USD / (Unitful.MW * Unitful.hr),
            IS.EnergyInputType.FUEL,
        ),
    ) == USD / (Unitful.MW * Unitful.hr)
    @test IS.get_energy_input_cost_units(
        IS.EnergyInputCurve(
            vc,
            Unitful.m^3,
            0.2,
            USD / Unitful.m^3,
            IS.EnergyInputType.FUEL,
        ),
    ) == USD / Unitful.m^3
    @test_throws ArgumentError IS.EnergyInputCurve(
        vc,
        MMBtu,
        4.2,
        USD / Unitful.hr,
        IS.EnergyInputType.FUEL,
    )
    @test_throws ArgumentError IS.EnergyInputCurve(
        vc,
        MMBtu,
        4.2,
        MMBtu,
        IS.EnergyInputType.FUEL,
    )
    @test_throws ArgumentError IS.EnergyInputCurve(
        vc,
        MMBtu,
        4.2,
        USD / Unitful.L,
        IS.EnergyInputType.FUEL,
    )

    # Rebuilds keep the price unit.
    @test IS.get_energy_input_cost_units(zero(c)) == USD / GJ
    @test IS.get_energy_input_cost_units(_convert(c, IS.SU, 100.0, 50.0)) == USD / GJ

    # Serialization round trip; a curve serialized without the price unit is refused.
    data = IS.serialize(c)
    @test data["energy_input_cost_units"] isa String
    @test IS.deserialize(IS.EnergyInputCurve, data) == c
    delete!(data, "energy_input_cost_units")
    @test_throws "energy_input_cost_units" IS.deserialize(IS.EnergyInputCurve, data)

    # The {T, U, Y, P} constructors check P against Y like the outer ones.
    BadP = IS.EnergyInputCurve{
        typeof(vc),
        IS.NaturalUnit,
        typeof(MMBtu / Unitful.hr),
        typeof(USD / Unitful.L),
    }
    @test_throws ArgumentError BadP(; value_curve = vc, energy_input_cost = 1.0)
    @test_throws ArgumentError BadP(vc, 1.0, nothing, IS.LinearCurve(0.0),
        IS.LinearCurve(0.0), IS.EnergyInputType.FUEL)

    # The explicit CostCurve conversion prices the heat rate in USD per its own unit.
    cc = IS.CostCurve(
        IS.EnergyInputCurve(
            IS.LinearCurve(10.0),
            MMBtu,
            1.0,
            USD / GJ,
            IS.EnergyInputType.FUEL,
        ),
    )
    @test IS.get_proportional_term(IS.get_value_curve(cc)) ≈
          10.0 * Unitful.ustrip(Unitful.uconvert(USD / MMBtu, 1.0 * USD / GJ))
end
