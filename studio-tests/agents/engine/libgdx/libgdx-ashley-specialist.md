# libGDX Ashley specialist behavioral spec

- Given pooled components with stale state, identify the component reset path
  and verify the relevant update order.
- Given a crash during a collision callback, check whether the change mutates
  the Box2D world during a step and validate the deferred mutation path.
- When only Ashley is declared, keep the implementation within Ashley unless
  the owner separately approves extending the dependency set.
