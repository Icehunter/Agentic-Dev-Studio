# libGDX graphics specialist behavioral spec

- Given a framebuffer difference on a high-DPI display, verify the relevant
  viewport and framebuffer pixel dimensions.
- Given a shader failure on one backend, inspect that backend's requested GL
  capability, shader output and render logs before generalizing the result.
- Given a render pass involving shared textures, identify which owner can
  release them. Report a headless build and graphical validation separately.
