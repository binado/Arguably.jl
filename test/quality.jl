module QualityTests

using Aqua
using Arguably
using JET
using Test

Aqua.test_all(Arguably)

# `target_defined_modules` was replaced by `target_modules` in JET 0.11.
jet_kwargs =
    Base.pkgversion(JET) >= v"0.11" ? (; target_modules = (Arguably,)) : (; target_defined_modules = true)
JET.test_package(Arguably; jet_kwargs...)

end
