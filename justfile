julia := env_var_or_default("JULIA", "julia")

default:
    just --list

instantiate:
    {{julia}} --project=. -e 'using Pkg; Pkg.instantiate()'

test:
    {{julia}} --project=. -e 'using Pkg; Pkg.test()'

fmt:
    {{julia}} --project=@runic -e 'using Runic; exit(Runic.main(ARGS))' -- -i src test examples

check-format:
    {{julia}} --project=@runic -e 'using Runic; exit(Runic.main(ARGS))' -- --check src test examples
