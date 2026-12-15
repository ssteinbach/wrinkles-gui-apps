# wrinkles-gui-apps

GUI visualizers and debuggers for [wrinkles](https://github.com/meshula/wrinkles),
being ported from `zgui_cimgui_implot_sokol` to
[Studiola-Zig](https://github.com/ssteinbach/Studiola-Zig) (RGFW/LabGL window, shared ImGui, MeshulaLab
orchestrator). Each app is its own executable that hands a
`Studiola.Activity` to `Studiola.app_wrapper.main`.

![Screenshot of visualizer app](app.png)

Both dependencies are path dependencies (see `build.zig.zon`): `wrinkles` at
`~/Documents/workspace/wrinkles` and `studiola` at `../Studiola-Zig`, which in
turn builds `../LabGL` and `../MeshulaLab`.

## Port status

Currently only otio-space-visualizer is up to date.  The rest will probably be
pruned or rebuilt.

## Building and running

```sh
zig build                    # build and install the ported apps (+ shared libs into zig-out/lib)
zig build --help             # list all install-*/run-* steps
zig build test               # run timeline_widget unit tests
zig build check              # compile check (for zls)
```

Apps:

| step                             | description                                    |
|----------------------------------|------------------------------------------------|
| `run-curvet`                     | Interactive curve editor and visualizer        |
| `run-otio-space-visualizer`      | Visualize OTIO timeline coordinate spaces      |

Pass arguments to an app with `--`, e.g.
`zig build run-otio-space-visualizer -- path/to/file.otio`.
