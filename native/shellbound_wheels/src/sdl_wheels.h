// SdlWheels: racing wheel input and force feedback for Godot, through SDL3.
//
// Godot 4.8 reads wheels as plain joysticks but has no force feedback API. This
// extension opens wheels with its own copy of SDL3 so it can drive SDL's haptic
// effects (DirectInput on Windows, evdev on Linux). It also asks Godot's built-in
// joypad driver to leave those wheels alone, because DirectInput force feedback
// needs exclusive access to the device.
#pragma once

#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>

#include <SDL3/SDL_haptic.h>
#include <SDL3/SDL_joystick.h>

#include <map>
#include <string>
#include <vector>

namespace shellbound {

class SdlWheels : public godot::Object {
	GDCLASS(SdlWheels, godot::Object);

public:
	// Called from the extension's CORE init, before Godot opens its joypads.
	static void early_init();
	static void early_shutdown();
	static SdlWheels *get_singleton();

	SdlWheels();
	~SdlWheels();

	bool is_available() const;
	godot::String get_last_error() const;
	godot::PackedStringArray get_hidden_from_godot() const;
	godot::PackedStringArray get_seen_devices() const;

	void poll();
	godot::PackedInt32Array get_wheel_ids() const;
	godot::Dictionary get_wheel_info(int p_id) const;
	int get_axis_count(int p_id) const;
	float get_axis(int p_id, int p_axis) const;
	int get_button_count(int p_id) const;
	bool is_button_pressed(int p_id, int p_button) const;
	int get_hat(int p_id, int p_hat) const;

	bool has_force_feedback(int p_id) const;
	godot::Dictionary get_force_feedback_features(int p_id) const;
	void set_gain(int p_id, float p_gain);
	void set_autocenter(int p_id, float p_strength);
	void set_constant_force(int p_id, float p_level);
	void set_spring(int p_id, float p_strength, float p_saturation);
	void set_damper(int p_id, float p_strength);
	void set_rumble(int p_id, float p_magnitude, int p_period_ms);
	void stop_forces(int p_id);

	// Test hooks: an SDL virtual wheel, so the SDL path can be checked without hardware.
	int debug_attach_virtual_wheel(int p_axes, int p_buttons);
	void debug_set_virtual_axis(int p_id, int p_axis, float p_value);
	void debug_set_virtual_button(int p_id, int p_button, bool p_pressed);
	void debug_detach_virtual_wheel(int p_id);

protected:
	static void _bind_methods();

private:
	struct Effect {
		int id = -1;
		bool running = false;
		SDL_HapticEffect data = {};
	};

	struct Wheel {
		SDL_Joystick *joystick = nullptr;
		SDL_Haptic *haptic = nullptr;
		Uint32 features = 0;
		Effect constant;
		Effect spring;
		Effect damper;
		Effect rumble;
	};

	static SdlWheels *singleton;
	static bool sdl_ready;
	// Plain C++ types: these exist before godot-cpp is initialised, so no Godot types here.
	static std::vector<std::string> hidden_from_godot;
	static std::string early_error;

	std::map<SDL_JoystickID, Wheel> wheels;
	godot::String last_error;

	static bool is_wheel(SDL_JoystickID p_id);
	void open_wheel(SDL_JoystickID p_id);
	void close_wheel(Wheel &p_wheel);
	const Wheel *find(int p_id) const;
	Wheel *find(int p_id);
	bool update_effect(Wheel &p_wheel, Effect &p_effect, bool p_active);
	void set_error(const char *p_where);
};

} // namespace shellbound
