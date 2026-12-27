# Checks

These test the parts of Omni that don't need an iPhone: layouts, saved settings, cropping, controller input, refresh timing and the JIT hand-off.

On a Mac with Xcode, from the project folder:

```sh
sh Tests/run.sh
```

Each check prints PASS or FAIL, and a failure shows its output. GitHub runs the same script when a check, or code it covers, changes. To run it yourself, open [the Checks workflow](../../../actions/workflows/checks.yml).

They don't open games or prove that JIT, refreshing, the external display or the controller's Home button work on a device. Those need trying on an iPhone.
