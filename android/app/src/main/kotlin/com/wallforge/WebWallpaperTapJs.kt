package com.wallforge

internal object WebWallpaperTapJs {
    val source = """
        const tapEvents = new WeakSet();
        ['click','dblclick','pointerdown','pointerup','touchstart','touchmove','touchend','wheel']
          .forEach(type => addEventListener(type, event => {
            if (tapEvents.has(event)) {
              if (type === 'click' && event.target.closest?.('a,area,button,input,form,label,select')) {
                event.preventDefault();
              }
              return;
            }
            event.preventDefault();
            // Some wallpapers initialize their scene through a programmatic click.
            if (event.isTrusted) event.stopImmediatePropagation();
          }, {capture:true, passive:false}));
        function tap(u, v) {
          if (paused || !ready || !Number.isFinite(u) || !Number.isFinite(v)) return;
          const x = Math.min(innerWidth - 1, Math.floor(u * innerWidth));
          const y = Math.min(innerHeight - 1, Math.floor(v * innerHeight));
          const target = document.elementFromPoint(x, y);
          if (!target) return;
          function send(type, buttons, detail) {
            const pointer = type.startsWith('pointer');
            if (pointer && !window.PointerEvent) return;
            const EventType = pointer ? PointerEvent : MouseEvent;
            const event = new EventType(type, {
              view:window, bubbles:true, composed:true, cancelable:true,
              clientX:x, clientY:y, screenX:x, screenY:y, buttons, detail,
              button: pointer && !detail ? -1 : 0, pointerType:'mouse', pointerId:1, isPrimary:true
            });
            tapEvents.add(event);
            target.dispatchEvent(event);
            tapEvents.delete(event);
          }
          send('pointermove', 0, 0); send('mousemove', 0, 0);
          send('pointerdown', 1, 1); send('mousedown', 1, 1);
          send('pointerup', 0, 1); send('mouseup', 0, 1);
          send('click', 0, 1);
        }
    """.trimIndent()
}
