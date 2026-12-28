-- Hide raw qcom-camss V4L2 nodes (/dev/video0..13) in PipeWire so applications
-- only see the two SoftISP-processed libcamera cameras (Front + Back).
table.insert(v4l2_monitor.rules, {
  matches = {
    {
      { "api.v4l2.cap.driver", "equals", "qcom-camss" },
    },
  },
  apply_properties = {
    ["device.disabled"] = true,
  },
})
