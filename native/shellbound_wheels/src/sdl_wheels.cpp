#include "sdl_wheels.h"

#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

#include <SDL3/SDL.h>

#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <vector>

#ifdef _WIN32
#include <windows.h>
#endif

using namespace godot;

namespace shellbound {

SdlWheels *SdlWheels::singleton = nullptr;
bool SdlWheels::sdl_ready = false;
std::vector<std::string> SdlWheels::hidden_from_godot;
std::string SdlWheels::early_error;

namespace {

// The hint Godot's own SDL reads when it opens joypads. Wheels listed here are left to us.
const char *GODOT_BLACKLIST_VAR = "SDL_JOYSTICK_BLACKLIST_DEVICES";

Sint16 to_level(float p_value) {
	const float v = std::fmax(-1.0f, std::fmin(1.0f, p_value));
	return (Sint16)std::lround(v * 32767.0f);
}

Uint16 to_unsigned(float p_value) {
	const float v = std::fmax(0.0f, std::fmin(1.0f, p_value));
	return (Uint16)std::lround(v * 65535.0f);
}

bool name_looks_like_wheel(const char *p_name) {
	if (!p_name) {
		return false;
	}
	std::string name(p_name);
	for (char &c : name) {
		c = (char)std::tolower((unsigned char)c);
	}
	static const char *const keywords[] = {
		"wheel", "racing", "driving force", "steering", "g25", "g27", "g29", "g920", "g923",
		"fanatec", "moza", "simucube", "simagic", "thrustmaster t", "t300", "t150", "t248", "tmx",
	};
	for (const char *k : keywords) {
		if (name.find(k) != std::string::npos) {
			return true;
		}
	}
	return false;
}

void set_env(const char *p_name, const std::string &p_value) {
#ifdef _WIN32
	// SDL reads the Win32 environment block, so set both it and the C runtime's copy.
	SetEnvironmentVariableA(p_name, p_value.c_str());
	_putenv_s(p_name, p_value.c_str());
#else
	setenv(p_name, p_value.c_str(), 1);
#endif
}

} // namespace

bool SdlWheels::is_wheel(SDL_JoystickID p_id) {
	if (SDL_GetJoystickTypeForID(p_id) == SDL_JOYSTICK_TYPE_WHEEL) {
		return true;
	}
	if (SDL_IsGamepad(p_id)) {
		return false;
	}
	return name_looks_like_wheel(SDL_GetJoystickNameForID(p_id));
}

void SdlWheels::early_init() {
	if (sdl_ready) {
		return;
	}
	SDL_SetHint(SDL_HINT_JOYSTICK_THREAD, "1");
	SDL_SetHint(SDL_HINT_NO_SIGNAL_HANDLERS, "1");
	SDL_SetHint(SDL_HINT_JOYSTICK_ALLOW_BACKGROUND_EVENTS, "1");
#ifdef _WIN32
	// Read wheels through DirectInput only: it is the Windows path with force feedback.
	// This also keeps our SDL off Raw Input, which allows one listener per process and
	// belongs to Godot's own joypad driver. These hints only affect this copy of SDL.
	SDL_SetHint(SDL_HINT_JOYSTICK_DIRECTINPUT, "1");
	SDL_SetHint(SDL_HINT_JOYSTICK_RAWINPUT, "0");
	SDL_SetHint(SDL_HINT_JOYSTICK_WGI, "0");
	SDL_SetHint(SDL_HINT_XINPUT_ENABLED, "0");
	SDL_SetHint(SDL_HINT_JOYSTICK_HIDAPI, "0");
	SDL_SetHint(SDL_HINT_JOYSTICK_GAMEINPUT, "0");
#endif
	if (!SDL_Init(SDL_INIT_JOYSTICK | SDL_INIT_HAPTIC)) {
		early_error = std::string("SDL_Init failed: ") + SDL_GetError();
		return;
	}
	sdl_ready = true;

	// Tell Godot's joypad driver (which starts after extensions) to skip the wheels we take.
	int count = 0;
	SDL_JoystickID *ids = SDL_GetJoysticks(&count);
	std::string list;
	const char *existing = std::getenv(GODOT_BLACKLIST_VAR);
	if (existing && *existing) {
		list = existing;
	}
	for (int i = 0; i < count; i++) {
		if (!is_wheel(ids[i])) {
			continue;
		}
		const Uint16 vid = SDL_GetJoystickVendorForID(ids[i]);
		const Uint16 pid = SDL_GetJoystickProductForID(ids[i]);
		if (vid == 0 && pid == 0) {
			continue;
		}
		char entry[32];
		std::snprintf(entry, sizeof(entry), "0x%04x/0x%04x", vid, pid);
		if (!list.empty()) {
			list += ",";
		}
		list += entry;
		const char *name = SDL_GetJoystickNameForID(ids[i]);
		hidden_from_godot.push_back(std::string(entry) + " " + (name ? name : ""));
	}
	SDL_free(ids);
	if (!hidden_from_godot.empty()) {
		set_env(GODOT_BLACKLIST_VAR, list);
	}
}

void SdlWheels::early_shutdown() {
	if (sdl_ready) {
		SDL_Quit();
		sdl_ready = false;
	}
}

SdlWheels *SdlWheels::get_singleton() {
	return singleton;
}

SdlWheels::SdlWheels() {
	singleton = this;
	last_error = String::utf8(early_error.c_str());
	poll();
}

SdlWheels::~SdlWheels() {
	for (auto &entry : wheels) {
		close_wheel(entry.second);
	}
	wheels.clear();
	if (singleton == this) {
		singleton = nullptr;
	}
}

bool SdlWheels::is_available() const {
	return sdl_ready;
}

String SdlWheels::get_last_error() const {
	return last_error;
}

PackedStringArray SdlWheels::get_hidden_from_godot() const {
	PackedStringArray result;
	for (const std::string &entry : hidden_from_godot) {
		result.push_back(String::utf8(entry.c_str()));
	}
	return result;
}

// Every controller our SDL can see, wheel or not: for diagnosing "no force feedback".
PackedStringArray SdlWheels::get_seen_devices() const {
	PackedStringArray result;
	if (!sdl_ready) {
		return result;
	}
	int count = 0;
	SDL_JoystickID *ids = SDL_GetJoysticks(&count);
	for (int i = 0; i < count; i++) {
		const char *name = SDL_GetJoystickNameForID(ids[i]);
		char entry[64];
		std::snprintf(entry, sizeof(entry), "%04x:%04x %s ", SDL_GetJoystickVendorForID(ids[i]),
				SDL_GetJoystickProductForID(ids[i]), is_wheel(ids[i]) ? "wheel" : "other");
		result.push_back(String::utf8(entry) + String::utf8(name ? name : "?"));
	}
	SDL_free(ids);
	return result;
}

void SdlWheels::set_error(const char *p_where) {
	last_error = String(p_where) + ": " + SDL_GetError();
}

void SdlWheels::poll() {
	if (!sdl_ready) {
		return;
	}
	SDL_UpdateJoysticks();
	// Drop SDL's own event queue; we read device state directly.
	SDL_FlushEvents(SDL_EVENT_FIRST, SDL_EVENT_LAST);

	int count = 0;
	SDL_JoystickID *ids = SDL_GetJoysticks(&count);
	std::vector<SDL_JoystickID> present(ids, ids + count);
	SDL_free(ids);

	for (auto it = wheels.begin(); it != wheels.end();) {
		bool still_here = false;
		for (SDL_JoystickID id : present) {
			still_here = still_here || id == it->first;
		}
		if (!still_here || !SDL_JoystickConnected(it->second.joystick)) {
			close_wheel(it->second);
			it = wheels.erase(it);
		} else {
			++it;
		}
	}
	for (SDL_JoystickID id : present) {
		if (wheels.find(id) == wheels.end() && is_wheel(id)) {
			open_wheel(id);
		}
	}
}

void SdlWheels::open_wheel(SDL_JoystickID p_id) {
	Wheel wheel;
	wheel.joystick = SDL_OpenJoystick(p_id);
	if (!wheel.joystick) {
		set_error("SDL_OpenJoystick");
		return;
	}
	if (SDL_IsJoystickHaptic(wheel.joystick)) {
		wheel.haptic = SDL_OpenHapticFromJoystick(wheel.joystick);
		if (wheel.haptic) {
			wheel.features = SDL_GetHapticFeatures(wheel.haptic);
			if (wheel.features & SDL_HAPTIC_GAIN) {
				SDL_SetHapticGain(wheel.haptic, 100);
			}
			// The game supplies its own centring force.
			if (wheel.features & SDL_HAPTIC_AUTOCENTER) {
				SDL_SetHapticAutocenter(wheel.haptic, 0);
			}
		} else {
			set_error("SDL_OpenHapticFromJoystick");
		}
	}

	SDL_HapticDirection steering = {};
	steering.type = SDL_HAPTIC_STEERING_AXIS;

	wheel.constant.data.type = SDL_HAPTIC_CONSTANT;
	wheel.constant.data.constant.direction = steering;
	wheel.constant.data.constant.length = SDL_HAPTIC_INFINITY;

	wheel.spring.data.type = SDL_HAPTIC_SPRING;
	wheel.spring.data.condition.direction = steering;
	wheel.spring.data.condition.length = SDL_HAPTIC_INFINITY;

	wheel.damper.data.type = SDL_HAPTIC_DAMPER;
	wheel.damper.data.condition.direction = steering;
	wheel.damper.data.condition.length = SDL_HAPTIC_INFINITY;

	wheel.rumble.data.type = SDL_HAPTIC_SINE;
	wheel.rumble.data.periodic.direction = steering;
	wheel.rumble.data.periodic.length = SDL_HAPTIC_INFINITY;
	wheel.rumble.data.periodic.period = 40;

	wheels[p_id] = wheel;
}

void SdlWheels::close_wheel(Wheel &p_wheel) {
	if (p_wheel.haptic) {
		SDL_StopHapticEffects(p_wheel.haptic);
		for (Effect *e : { &p_wheel.constant, &p_wheel.spring, &p_wheel.damper, &p_wheel.rumble }) {
			if (e->id >= 0) {
				SDL_DestroyHapticEffect(p_wheel.haptic, e->id);
				e->id = -1;
			}
		}
		SDL_CloseHaptic(p_wheel.haptic);
		p_wheel.haptic = nullptr;
	}
	if (p_wheel.joystick) {
		SDL_CloseJoystick(p_wheel.joystick);
		p_wheel.joystick = nullptr;
	}
}

const SdlWheels::Wheel *SdlWheels::find(int p_id) const {
	auto it = wheels.find((SDL_JoystickID)p_id);
	return it == wheels.end() ? nullptr : &it->second;
}

SdlWheels::Wheel *SdlWheels::find(int p_id) {
	auto it = wheels.find((SDL_JoystickID)p_id);
	return it == wheels.end() ? nullptr : &it->second;
}

PackedInt32Array SdlWheels::get_wheel_ids() const {
	PackedInt32Array result;
	for (const auto &entry : wheels) {
		result.push_back((int)entry.first);
	}
	return result;
}

Dictionary SdlWheels::get_wheel_info(int p_id) const {
	Dictionary info;
	const Wheel *w = find(p_id);
	if (!w) {
		return info;
	}
	info["name"] = String::utf8(SDL_GetJoystickName(w->joystick));
	info["vendor_id"] = (int)SDL_GetJoystickVendor(w->joystick);
	info["product_id"] = (int)SDL_GetJoystickProduct(w->joystick);
	char guid[64] = {};
	SDL_GUIDToString(SDL_GetJoystickGUID(w->joystick), guid, sizeof(guid));
	info["guid"] = String(guid);
	info["axes"] = SDL_GetNumJoystickAxes(w->joystick);
	info["buttons"] = SDL_GetNumJoystickButtons(w->joystick);
	info["hats"] = SDL_GetNumJoystickHats(w->joystick);
	info["force_feedback"] = w->haptic != nullptr;
	return info;
}

int SdlWheels::get_axis_count(int p_id) const {
	const Wheel *w = find(p_id);
	return w ? SDL_GetNumJoystickAxes(w->joystick) : 0;
}

float SdlWheels::get_axis(int p_id, int p_axis) const {
	const Wheel *w = find(p_id);
	if (!w) {
		return 0.0f;
	}
	const Sint16 raw = SDL_GetJoystickAxis(w->joystick, p_axis);
	// Same mapping Godot uses for raw joystick axes: -32768..32767 -> -1..1.
	return ((raw - SDL_JOYSTICK_AXIS_MIN) / (float)(SDL_JOYSTICK_AXIS_MAX - SDL_JOYSTICK_AXIS_MIN) - 0.5f) * 2.0f;
}

int SdlWheels::get_button_count(int p_id) const {
	const Wheel *w = find(p_id);
	return w ? SDL_GetNumJoystickButtons(w->joystick) : 0;
}

bool SdlWheels::is_button_pressed(int p_id, int p_button) const {
	const Wheel *w = find(p_id);
	return w && SDL_GetJoystickButton(w->joystick, p_button);
}

int SdlWheels::get_hat(int p_id, int p_hat) const {
	const Wheel *w = find(p_id);
	return w ? (int)SDL_GetJoystickHat(w->joystick, p_hat) : 0;
}

bool SdlWheels::has_force_feedback(int p_id) const {
	const Wheel *w = find(p_id);
	return w && w->haptic;
}

Dictionary SdlWheels::get_force_feedback_features(int p_id) const {
	Dictionary f;
	const Wheel *w = find(p_id);
	const Uint32 bits = w ? w->features : 0;
	f["constant"] = (bits & SDL_HAPTIC_CONSTANT) != 0;
	f["spring"] = (bits & SDL_HAPTIC_SPRING) != 0;
	f["damper"] = (bits & SDL_HAPTIC_DAMPER) != 0;
	f["sine"] = (bits & SDL_HAPTIC_SINE) != 0;
	f["gain"] = (bits & SDL_HAPTIC_GAIN) != 0;
	f["autocenter"] = (bits & SDL_HAPTIC_AUTOCENTER) != 0;
	return f;
}

void SdlWheels::set_gain(int p_id, float p_gain) {
	Wheel *w = find(p_id);
	if (w && w->haptic && (w->features & SDL_HAPTIC_GAIN)) {
		SDL_SetHapticGain(w->haptic, (int)std::lround(std::fmax(0.0f, std::fmin(1.0f, p_gain)) * 100.0f));
	}
}

void SdlWheels::set_autocenter(int p_id, float p_strength) {
	Wheel *w = find(p_id);
	if (w && w->haptic && (w->features & SDL_HAPTIC_AUTOCENTER)) {
		SDL_SetHapticAutocenter(w->haptic, (int)std::lround(std::fmax(0.0f, std::fmin(1.0f, p_strength)) * 100.0f));
	}
}

bool SdlWheels::update_effect(Wheel &p_wheel, Effect &p_effect, bool p_active) {
	if (!p_wheel.haptic || !(p_wheel.features & p_effect.data.type)) {
		return false;
	}
	if (!p_active) {
		if (p_effect.running) {
			SDL_StopHapticEffect(p_wheel.haptic, p_effect.id);
			p_effect.running = false;
		}
		return true;
	}
	if (p_effect.id < 0) {
		p_effect.id = SDL_CreateHapticEffect(p_wheel.haptic, &p_effect.data);
		if (p_effect.id < 0) {
			set_error("SDL_CreateHapticEffect");
			return false;
		}
	} else if (!SDL_UpdateHapticEffect(p_wheel.haptic, p_effect.id, &p_effect.data)) {
		set_error("SDL_UpdateHapticEffect");
		return false;
	}
	if (!p_effect.running) {
		if (!SDL_RunHapticEffect(p_wheel.haptic, p_effect.id, 1)) {
			set_error("SDL_RunHapticEffect");
			return false;
		}
		p_effect.running = true;
	}
	return true;
}

void SdlWheels::set_constant_force(int p_id, float p_level) {
	Wheel *w = find(p_id);
	if (!w) {
		return;
	}
	w->constant.data.constant.level = to_level(p_level);
	update_effect(*w, w->constant, std::fabs(p_level) > 0.001f);
}

void SdlWheels::set_spring(int p_id, float p_strength, float p_saturation) {
	Wheel *w = find(p_id);
	if (!w) {
		return;
	}
	SDL_HapticCondition &c = w->spring.data.condition;
	c.right_coeff[0] = c.left_coeff[0] = to_level(p_strength);
	c.right_sat[0] = c.left_sat[0] = to_unsigned(p_saturation);
	c.center[0] = 0;
	c.deadband[0] = 0;
	update_effect(*w, w->spring, p_strength > 0.001f);
}

void SdlWheels::set_damper(int p_id, float p_strength) {
	Wheel *w = find(p_id);
	if (!w) {
		return;
	}
	SDL_HapticCondition &c = w->damper.data.condition;
	c.right_coeff[0] = c.left_coeff[0] = to_level(p_strength);
	c.right_sat[0] = c.left_sat[0] = 0xFFFF;
	update_effect(*w, w->damper, p_strength > 0.001f);
}

void SdlWheels::set_rumble(int p_id, float p_magnitude, int p_period_ms) {
	Wheel *w = find(p_id);
	if (!w) {
		return;
	}
	SDL_HapticPeriodic &p = w->rumble.data.periodic;
	p.magnitude = to_level(p_magnitude);
	p.period = (Uint16)std::max(1, std::min(p_period_ms, 1000));
	update_effect(*w, w->rumble, p_magnitude > 0.001f);
}

void SdlWheels::stop_forces(int p_id) {
	Wheel *w = find(p_id);
	if (!w || !w->haptic) {
		return;
	}
	SDL_StopHapticEffects(w->haptic);
	for (Effect *e : { &w->constant, &w->spring, &w->damper, &w->rumble }) {
		e->running = false;
	}
}

int SdlWheels::debug_attach_virtual_wheel(int p_axes, int p_buttons) {
	if (!sdl_ready) {
		return -1;
	}
	SDL_VirtualJoystickDesc desc;
	SDL_INIT_INTERFACE(&desc);
	desc.type = SDL_JOYSTICK_TYPE_WHEEL;
	desc.naxes = (Uint16)p_axes;
	desc.nbuttons = (Uint16)p_buttons;
	desc.name = "Shellbound virtual wheel";
	const SDL_JoystickID id = SDL_AttachVirtualJoystick(&desc);
	if (id == 0) {
		set_error("SDL_AttachVirtualJoystick");
		return -1;
	}
	poll();
	return (int)id;
}

void SdlWheels::debug_set_virtual_axis(int p_id, int p_axis, float p_value) {
	Wheel *w = find(p_id);
	if (w) {
		const float v = std::fmax(-1.0f, std::fmin(1.0f, p_value));
		SDL_SetJoystickVirtualAxis(w->joystick, p_axis, (Sint16)std::lround((v + 1.0f) / 2.0f * 65535.0f - 32768.0f));
	}
}

void SdlWheels::debug_set_virtual_button(int p_id, int p_button, bool p_pressed) {
	Wheel *w = find(p_id);
	if (w) {
		SDL_SetJoystickVirtualButton(w->joystick, p_button, p_pressed);
	}
}

void SdlWheels::debug_detach_virtual_wheel(int p_id) {
	if (sdl_ready && SDL_IsJoystickVirtual((SDL_JoystickID)p_id)) {
		SDL_DetachVirtualJoystick((SDL_JoystickID)p_id);
		poll();
	}
}

void SdlWheels::_bind_methods() {
	ClassDB::bind_method(D_METHOD("is_available"), &SdlWheels::is_available);
	ClassDB::bind_method(D_METHOD("get_last_error"), &SdlWheels::get_last_error);
	ClassDB::bind_method(D_METHOD("get_hidden_from_godot"), &SdlWheels::get_hidden_from_godot);
	ClassDB::bind_method(D_METHOD("get_seen_devices"), &SdlWheels::get_seen_devices);
	ClassDB::bind_method(D_METHOD("poll"), &SdlWheels::poll);
	ClassDB::bind_method(D_METHOD("get_wheel_ids"), &SdlWheels::get_wheel_ids);
	ClassDB::bind_method(D_METHOD("get_wheel_info", "id"), &SdlWheels::get_wheel_info);
	ClassDB::bind_method(D_METHOD("get_axis_count", "id"), &SdlWheels::get_axis_count);
	ClassDB::bind_method(D_METHOD("get_axis", "id", "axis"), &SdlWheels::get_axis);
	ClassDB::bind_method(D_METHOD("get_button_count", "id"), &SdlWheels::get_button_count);
	ClassDB::bind_method(D_METHOD("is_button_pressed", "id", "button"), &SdlWheels::is_button_pressed);
	ClassDB::bind_method(D_METHOD("get_hat", "id", "hat"), &SdlWheels::get_hat);
	ClassDB::bind_method(D_METHOD("has_force_feedback", "id"), &SdlWheels::has_force_feedback);
	ClassDB::bind_method(D_METHOD("get_force_feedback_features", "id"), &SdlWheels::get_force_feedback_features);
	ClassDB::bind_method(D_METHOD("set_gain", "id", "gain"), &SdlWheels::set_gain);
	ClassDB::bind_method(D_METHOD("set_autocenter", "id", "strength"), &SdlWheels::set_autocenter);
	ClassDB::bind_method(D_METHOD("set_constant_force", "id", "level"), &SdlWheels::set_constant_force);
	ClassDB::bind_method(D_METHOD("set_spring", "id", "strength", "saturation"), &SdlWheels::set_spring);
	ClassDB::bind_method(D_METHOD("set_damper", "id", "strength"), &SdlWheels::set_damper);
	ClassDB::bind_method(D_METHOD("set_rumble", "id", "magnitude", "period_ms"), &SdlWheels::set_rumble);
	ClassDB::bind_method(D_METHOD("stop_forces", "id"), &SdlWheels::stop_forces);
	ClassDB::bind_method(D_METHOD("debug_attach_virtual_wheel", "axes", "buttons"), &SdlWheels::debug_attach_virtual_wheel);
	ClassDB::bind_method(D_METHOD("debug_set_virtual_axis", "id", "axis", "value"), &SdlWheels::debug_set_virtual_axis);
	ClassDB::bind_method(D_METHOD("debug_set_virtual_button", "id", "button", "pressed"), &SdlWheels::debug_set_virtual_button);
	ClassDB::bind_method(D_METHOD("debug_detach_virtual_wheel", "id"), &SdlWheels::debug_detach_virtual_wheel);
}

} // namespace shellbound
