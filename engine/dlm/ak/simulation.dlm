module ak.simulation
import ak.scene
import ak.raster
import ak.input
import ak.clock

native {
    fn ak_simulation_input(camera: AkRasterCamera, actions: AkInputActions) -> AkCharacterInput {
        let view: AkQuat = camera.view;
        let basis: AkQuat = AkQuat(-view.x,-view.y,-view.z,view.w);
        let local: AkVec3 = AkVec3(ak_input_axis(actions,19,20),0.0,ak_input_axis(actions,18,17));
        let direction: AkVec3 = ak_geo_rotate(basis,ak_character_limit(local,1.0));
        return AkCharacterInput(direction,ak_input_triggered(actions.pressed,30),true);
    }

    fn ak_simulation_tick(scene: &mut AkScene, command: AkCharacterInput, seconds: F64) -> Bool {
        let max: F64 = cast<F64>(from_bits<F32>(U32(2139095039)));
        if seconds > 0.0 && seconds <= max {
            let dt: F32 = cast<F32>(seconds);
            if ak_character_advance(&mut scene.characters,&mut scene.physics,command,dt) &&
                ak_physics_step(&mut scene.physics,dt) { return true; }
        }
        return false;
    }
}
