# Networking regression

Run `python3 tests/network_regression.py` from the repository root with Terraform and Python 3.10+.
The runner creates an isolated copy, initializes with the locked providers and no backend,
and prints the path to its test logs. It requires access to provider packages.

The ordinary root tests cover assertions available through the public module contract.
The full runner also adds assertions from the .inc files and generates access to child
attributes only inside the temporary directory. Each negative fixture runs separately.
Acceptance requires a completed run, the expected exit code and matching resource
condition, source location and diagnostic text. A missing Terraform address limits
verification to the declaration. The selected instance cannot then be confirmed.

The IAM, security, mutation and review suites run separately. The security checker
removes the assertion outputs before evaluating policy. No AWS state is consulted.
