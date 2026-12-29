"""Export the open café scene with the settings used by the Godot runtime."""
from pathlib import Path
import sys


def export(scene, output):
    import bpy

    if output.suffix.lower() != '.glb' or output.exists():
        raise ValueError('Choose a new .glb path; the exporter does not overwrite files.')
    if scene.camera is None or scene.camera.name != 'ViewMain':
        raise ValueError('Open the café scene with ViewMain active.')

    bpy.ops.object.select_all(action='DESELECT')
    excluded = ('offline_only', 'ev2_retired', 'art_slice_retired')
    for obj in scene.objects:
        if obj.type in {'MESH', 'EMPTY', 'CAMERA'} and not any(obj.get(k) for k in excluded):
            obj.select_set(True)
    result = bpy.ops.export_scene.gltf(
        filepath=str(output), export_format='GLB', use_selection=True, export_cameras=True,
        export_lights=False, export_extras=True, export_apply=True, export_animations=False,
        export_yup=True, export_vertex_color='ACTIVE', export_all_vertex_colors=True,
    )
    if result != {'FINISHED'} or not output.is_file():
        raise RuntimeError(f'Export failed: {result}')


if __name__ == '__main__':
    import bpy

    args = sys.argv[sys.argv.index('--') + 1:]
    if len(args) != 1:
        raise SystemExit('Expected one output .glb path after --')
    export(bpy.context.scene, Path(args[0]).absolute())
