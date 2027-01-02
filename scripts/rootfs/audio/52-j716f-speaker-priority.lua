-- Lower raw internal quad-speaker ALSA sink below j716f_speaker_eq_sink (950)
-- so Tuned EQ stays default over raw speakers (900 < 950) while USB-C audio
-- (1000..1009) and Bluetooth A2DP/HFP (1010) auto-switch when connected.
table.insert(alsa_monitor.rules, {
  matches = {
    {
      { "node.name", "equals", "alsa_output.platform-sound.HiFi__hw_L2021_0__sink" },
    },
  },
  apply_properties = {
    ["priority.driver"] = 900,
    ["priority.session"] = 900,
  },
})
