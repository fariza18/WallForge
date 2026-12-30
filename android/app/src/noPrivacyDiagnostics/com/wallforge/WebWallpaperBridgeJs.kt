package com.wallforge

internal object WebWallpaperBridgeJs {
    val source = """
        (() => {
          'use strict';
          if (window.__wallforge) return;
          ${WebWallpaperCompatJs.source}
          let fps = 30, paused = true, audioActive = false, pendingAudioZero = false, last = 0, lastAudio = -Infinity, next = 1, timer = 0;
          const callbacks = new Map(), listeners = {}, latest = {};
          const audioData = new Float32Array(128);
          const nativeFrame = window.requestAnimationFrame.bind(window);
          const cancelFrame = window.cancelAnimationFrame.bind(window);
          function tick(now) {
            timer = 0;
            if (paused) return;
            if (now - last >= 1000 / fps - 0.5) {
              last = now;
              if (audioActive && typeof window.__wallforgeAudio === 'function' && now - lastAudio >= 1000 / 30 - 0.5) {
                lastAudio = now;
                try { window.__wallforgeAudio(audioData); } catch (_) {}
              }
              const batch = [...callbacks.entries()];
              callbacks.clear();
              batch.forEach(([, callback]) => { try { callback(now); } catch (_) {} });
            }
            schedule();
          }
          function schedule() {
            if (!paused && !timer && (callbacks.size || (audioActive && typeof window.__wallforgeAudio === 'function'))) {
              timer = nativeFrame(tick);
            }
          }
          window.requestAnimationFrame = callback => {
            const key = next++; callbacks.set(key, callback); schedule(); return key;
          };
          window.cancelAnimationFrame = key => callbacks.delete(key);
          window.wallpaperRegisterAudioListener = callback => {
            window.__wallforgeAudio = typeof callback === 'function' ? callback : null;
            lastAudio = -Infinity;
            schedule();
          };
          window.wallpaperMediaIntegration = Object.freeze({PLAYBACK_STOPPED:0, PLAYBACK_PLAYING:1, PLAYBACK_PAUSED:2});
          ['Status','Properties','Thumbnail','Playback','Timeline'].forEach(kind => {
            listeners[kind] = null;
            window['wallpaperRegisterMedia' + kind + 'Listener'] = callback => {
              listeners[kind] = typeof callback === 'function' ? callback : null;
              if (!listeners[kind]) return;
              if (latest[kind]) { try { callback(latest[kind]); } catch (_) {} }
            };
          });
          let propertyListener = null, properties = {}, language = 'zh-chs', notifyQueued = false, ready = false;
          let lastGeneral = null, lastPaused = null, lastPropertyValues = null;
          function signature(value) {
            if (value === null || typeof value !== 'object') return JSON.stringify(value);
            if (Array.isArray(value)) return '[' + value.map(signature).join(',') + ']';
            return '{' + Object.keys(value).sort().map(key => JSON.stringify(key) + ':' + signature(value[key])).join(',') + '}';
          }
          function notify() {
            if (!propertyListener) return;
            const listener = propertyListener;
            const general = JSON.stringify({fps, language});
            if (general !== lastGeneral) {
              lastGeneral = general;
              try { listener.applyGeneralProperties?.({fps, language}); } catch (_) {}
            }
            if (propertyListener !== listener) return;
            const changedProperties = {}, nextValues = {};
            const firstProperties = lastPropertyValues === null;
            Object.keys(properties).forEach(key => {
              nextValues[key] = signature(properties[key]);
              if (firstProperties || lastPropertyValues[key] !== nextValues[key]) {
                changedProperties[key] = properties[key];
              }
            });
            Object.keys(lastPropertyValues || {}).forEach(key => {
              if (!(key in properties)) changedProperties[key] = undefined;
            });
            lastPropertyValues = nextValues;
            if (firstProperties || Object.keys(changedProperties).length) {
              try { listener.applyUserProperties?.(changedProperties); } catch (_) { }
            }
            if (propertyListener !== listener) return;
            if (lastPaused === null || lastPaused !== paused) {
              lastPaused = paused;
              try { listener.setPaused?.(paused); } catch (_) {}
            }
          }
          function queueNotify() {
            if (!ready || !propertyListener || notifyQueued) return;
            notifyQueued = true;
            Promise.resolve().then(() => { notifyQueued = false; notify(); });
          }
          Object.defineProperty(window, 'wallpaperPropertyListener', {
            configurable: false, get: () => propertyListener,
            set: value => {
              if (propertyListener !== value) {
                lastGeneral = null; lastPaused = null; lastPropertyValues = null;
              }
              propertyListener = value; if (ready) queueNotify();
            }
          });
          try { Object.defineProperty(navigator, 'serviceWorker', {value:undefined}); } catch (_) {}
          window.WebSocket = function() { throw new Error('Offline wallpaper'); };
          ['click','dblclick','pointerdown','pointerup','touchstart','touchmove','touchend','wheel']
            .forEach(type => addEventListener(type, event => {
              event.preventDefault(); event.stopImmediatePropagation();
            }, {capture:true, passive:false}));
          window.__wallforge = Object.freeze({
            apply(state) {
              fps = state.fps === 30 ? 30 : 60;
              language = state.language || 'zh-chs';
              window.__wallforgeSetMuted?.(!!state.muted || !!state.paused);
              const wasPaused = paused;
              paused = !!state.paused;
              window.__wallforgeSetPaused?.(paused);
              properties = state.properties || {};
              if (paused && timer) { cancelFrame(timer); timer = 0; }
              if (wasPaused && !paused) { last = 0; lastAudio = -Infinity; }
              if (!paused && !audioActive && pendingAudioZero && typeof window.__wallforgeAudio === 'function') {
                pendingAudioZero = false;
                try { window.__wallforgeAudio(audioData); } catch (_) {}
              }
              ready = true;
              queueNotify(); schedule();
            },
            audio(bins) {
              const hasBins = Array.isArray(bins) && bins.length > 0;
              if (!hasBins) {
                audioData.fill(0);
                const wasActive = audioActive;
                audioActive = false;
                if (wasActive && typeof window.__wallforgeAudio === 'function') {
                  if (!paused) {
                    pendingAudioZero = false;
                    try { window.__wallforgeAudio(audioData); } catch (_) {}
                  } else {
                    pendingAudioZero = true;
                  }
                }
                return;
              }
              pendingAudioZero = false;
              for (let i = 0; i < 128; i++) audioData[i] = Number.isFinite(bins[i]) ? bins[i] : 0;
              audioActive = true;
              schedule();
            },
            parallax(nx, ny) {
              const x = Math.max(0, Math.min(1, (nx + 1) * 0.5)) * window.innerWidth;
              const y = Math.max(0, Math.min(1, (ny + 1) * 0.5)) * window.innerHeight;
              const target = document.elementFromPoint(x, y) || document.body || document;
              target.dispatchEvent(new MouseEvent('mousemove', {
                bubbles: true, view: window, clientX: x, clientY: y, screenX: x, screenY: y
              }));
            },
            media(events) {
              Object.entries(events).forEach(([kind, value]) => {
                latest[kind] = value;
                try { listeners[kind]?.(value); } catch (_) {}
              });
            }
          });
        })();
    """.trimIndent()
}
