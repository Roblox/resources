import * as THREE from "three";

// The light cap of a glow book (books.js withGlow). A BillboardGui blends a soft book by its alpha, so a glow whose
// middle reaches alpha 0.9 or more paints an opaque cream disc over the target instead of lighting it (uncapped,
// hit_spark_glow reaches 0.96, counter_big_glow 0.97, cleave_glow 1.0). The cap is one pass drawn last on the glow's
// layer: it copies the frame drawn so far and scales each pixel's colour and alpha together (the frame holds
// premultiplied colour), so its own colour stays and only its cover changes. Alpha up to `knee` stays as it is; above
// it, alpha bends smoothly toward `alpha` and never reaches it. `deepen` (0 to 1) moves the glow's colour a step deeper
// than its core, more saturated and a little darker, where the glow is strong, so it tints what it covers and does not
// whiten it.
export function capGlow(effect, { alpha = 0.45, knee = 0.28, deepen = 0, layer = "glow" } = {}) {
	const uniforms = {
		uFrame: { value: null },
		uCap: { value: alpha },
		uKnee: { value: Math.min(knee, alpha - 0.01) },
		uDeepen: { value: deepen },
	};
	const material = new THREE.ShaderMaterial({
		uniforms,
		vertexShader: /* glsl */ `
			void main() {
				gl_Position = vec4(position.xy, 0.0, 1.0);
			}
		`,
		fragmentShader: /* glsl */ `
			uniform sampler2D uFrame;
			uniform float uCap;
			uniform float uKnee;
			uniform float uDeepen;
			void main() {
				vec4 c = texelFetch(uFrame, ivec2(gl_FragCoord.xy), 0);
				float a = c.a;
				if (a < 0.002) {
					gl_FragColor = vec4(0.0);
					return;
				}
				float room = uCap - uKnee;
				float capped = a <= uKnee ? a : uKnee + room * (1.0 - exp(-(a - uKnee) / room));
				vec3 straight = c.rgb / a;
				float strong = smoothstep(0.1, 0.6, a);
				float luma = dot(straight, vec3(0.2126, 0.7152, 0.0722));
				vec3 deep = clamp(vec3(luma) + (straight - vec3(luma)) * 1.35, 0.0, 1.0) * 0.9;
				straight = mix(straight, deep, uDeepen * strong);
				gl_FragColor = vec4(straight * capped, capped);
			}
		`,
		blending: THREE.NoBlending,
		transparent: true,
		depthTest: false,
		depthWrite: false,
	});
	const mesh = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), material);
	mesh.userData = { layer };
	mesh.renderOrder = 1e6;
	mesh.frustumCulled = false;
	const size = new THREE.Vector2();
	let frame = null;
	mesh.onBeforeRender = (renderer) => {
		renderer.getDrawingBufferSize(size);
		if (!frame || frame.image.width !== size.x || frame.image.height !== size.y) {
			if (frame) frame.dispose();
			frame = new THREE.FramebufferTexture(size.x, size.y);
			uniforms.uFrame.value = frame;
		}
		renderer.copyFramebufferToTexture(frame);
	};
	effect.root.add(mesh);
	return effect;
}
