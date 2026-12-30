shader_type canvas_item;

// 다키스트 던전 풍 고딕 비네팅 · 횃불 온기 파동 · 위기 맥동 오버레이 셰이더.
// 도트 아트 선명도를 유지하기 위해 화면 중앙부는 투명하게 두고 가장자리 중심으로 분위기와 조명을 합성한다.

uniform float vignette_intensity : hint_range(0.0, 1.0) = 0.42;
uniform float vignette_softness : hint_range(0.1, 1.0) = 0.48;
uniform vec4 vignette_color : source_color = vec4(0.03, 0.02, 0.04, 1.0);
uniform vec4 torch_tint : source_color = vec4(1.0, 0.62, 0.22, 1.0);
uniform float torch_warmth : hint_range(0.0, 0.5) = 0.14;
uniform float danger_pulse : hint_range(0.0, 1.0) = 0.0;
uniform float boss_phase2 : hint_range(0.0, 1.0) = 0.0;
uniform bool still_motion = false;
uniform float ink_flash : hint_range(0.0, 1.0) = 0.0;

void fragment() {
	float t = still_motion ? 0.0 : TIME;
	float impact = still_motion ? 0.0 : ink_flash;
	vec2 centered = UV - vec2(0.5);
	float dist = length(centered * vec2(1.15, 0.95));

	// 화면 가장자리 비네팅 마스크
	float edge = smoothstep(0.32, 0.32 + vignette_softness, dist);
	float vig_alpha = clamp(edge * vignette_intensity, 0.0, 0.85);

	// 횃불 온기 파동 (중앙~중간 가장자리에 은은한 호박빛 호흡)
	float flicker = 0.85 + 0.15 * sin(t * 3.2) * cos(t * 1.9);
	float warm_ring = (1.0 - smoothstep(0.18, 0.75, dist)) * torch_warmth * flicker;

	// 위기(스트레스 임계/저광원/전멸) 시 가장자리 핏빛 맥동
	float heartbeat = 0.55 + 0.45 * sin(t * 4.8);
	float danger_edge = smoothstep(0.28, 0.78, dist) * danger_pulse * heartbeat * 0.48;

	// 보스 2페이즈 균열 자색(#7C588C) · 암자흑 침식 오라 (아트 바이블 섹션 4.3)
	float rift_wave = 0.65 + 0.35 * sin(t * 2.4 + dist * 4.0);
	float phase2_edge = smoothstep(0.22, 0.82, dist) * boss_phase2 * rift_wave * 0.52;

	vec3 col = vignette_color.rgb * vig_alpha;
	col += torch_tint.rgb * warm_ring;
	col += vec3(0.78, 0.08, 0.12) * danger_edge;
	col += vec3(0.49, 0.35, 0.55) * phase2_edge;

	// 아트 바이블 섹션 2: 타격 순간 0.15초 잉크 먹물 히트플래시(배경 먹색 압박)
	col = mix(col, vec3(0.047, 0.039, 0.035), impact * 0.85);

	float final_alpha = clamp(vig_alpha + warm_ring * 0.35 + danger_edge + phase2_edge * 0.6 + impact * 0.45, 0.0, 0.90);
	COLOR = vec4(col, final_alpha);
}
