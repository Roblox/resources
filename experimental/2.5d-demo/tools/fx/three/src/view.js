import * as THREE from "three";

// The field camera of src/shared/ViewConfig.json, as src/shared/CameraFrame computes it: yaw 0 looks
// toward -Z, pitch looks down from level. back points from the focus to the camera; right and up are the
// screen's axes, which BillboardGui.StudsOffset also uses.
export function cameraAxes(view) {
	const yaw = THREE.MathUtils.degToRad(view.yaw);
	const pitch = THREE.MathUtils.degToRad(view.pitch);
	const back = new THREE.Vector3(Math.sin(yaw) * Math.cos(pitch), Math.sin(pitch), Math.cos(yaw) * Math.cos(pitch));
	const ahead = new THREE.Vector3(-back.x, 0, -back.z).normalize();
	const right = ahead.clone().cross(new THREE.Vector3(0, 1, 0));
	const up = back.clone().cross(right);
	return { back, right, up };
}

// A floor book's axes (books.js `floor`): straight down onto the ground, with the view's right as the
// screen's right and the screen's up pointing away from the camera.
export function floorAxes(view) {
	const { right } = cameraAxes(view);
	const back = new THREE.Vector3(0, 1, 0);
	const up = back.clone().cross(right);
	return { back, right, up };
}

// Turns every card marked userData.facesCamera to face the camera, as a BillboardGui does.
const parentTurn = new THREE.Quaternion();
export function faceCamera(scene, camera) {
	scene.updateMatrixWorld();
	scene.traverseVisible((o) => {
		if (!o.userData.facesCamera) return;
		o.parent.getWorldQuaternion(parentTurn);
		o.quaternion.copy(parentTurn.invert().multiply(camera.quaternion));
	});
}
