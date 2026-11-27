'use strict';
// Experimental offline patch for CODE 26.04.6.1.1. Never modifies input.
const fs = require('node:fs');
const path = require('node:path');
const start = '    onMultiTouchStart(e) {';
const end = '\n  };\n  _be.wheelPixelsPerLevel';
function patch(source) {
  const marker = source.indexOf('  const _be = class _be extends ni {');
  const begin = source.indexOf(start, marker);
  const finish = source.indexOf(end, begin);
  const duplicate = source.indexOf(start, begin + 1);
  if (marker < 0 || begin < 0 || finish < 0 || (duplicate !== -1 && duplicate < finish)) throw Error('Unsupported bundle: pinch handler not unique');
  const original = source.slice(begin, finish);
  if (!original.includes('this.pinchTargetZoom = app.activeDocument.getScaleZoom(n, this.pinchStartZoom)') || !original.includes('this.zoomTo(i, this.pinchAnchor, false')) throw Error('Unsupported pinch handler');
  const replacement = `    onMultiTouchStart(e) {
      this.cancelPinchPreview(); if (this.pinchPreviewLayout) return; this.pinchCancelled = false; this.pinchStartDistance = null; this.pinchStartZoom = app.map.getZoom(); this.pinchAnchor = null; this.pinchAnchorOnCanvas = null; this.pinchTargetZoom = null;
    }
    onMultiTouchMove(e, t, i) {
      const layout = this.layout;
      if (this.pinchCancelled || !layout || !this.inDocumentArea(e)) return;
      if (this.pinchStartDistance === null) {
        if (!t || app.sectionContainer.getAnimatingSectionName()) return;
        this.pinchStartDistance = t; this.pinchAnchor = layout.canvasToDocumentPoint(e); this.pinchAnchorOnCanvas = e.clone();
        this.pinchPreviewLayout = layout;
        this.pinchCancel = () => this.cancelPinchPreview();
        this.pinchVisibility = () => { if (document.hidden) this.cancelPinchPreview(); };
        try {
          app.sectionContainer.canvas.addEventListener('touchcancel', this.pinchCancel, { once: true });
          window.addEventListener('blur', this.pinchCancel, { once: true });
          window.addEventListener('pagehide', this.pinchCancel, { once: true });
          document.addEventListener('visibilitychange', this.pinchVisibility);
          layout.beginZoom(this.pinchAnchor);
        } catch (error) { console.warn('pinch preview unavailable', error); this.cancelPinchPreview(); }
        return;
      }
      if (!t || !this.pinchStartDistance) return;
      const scale = t / this.pinchStartDistance;
      try { this.pinchTargetZoom = app.map._limitZoom(app.activeDocument.getScaleZoom(scale, this.pinchStartZoom)); }
      catch (error) { console.warn('pinch target failed', error); this.cancelPinchPreview(); return; }
      if (this.pinchPreviewLayout) {
        try { this.pinchFrameScale = app.activeDocument.getZoomScale(this.pinchTargetZoom, this.pinchStartZoom);
          if (!this.pinchFrame) this.pinchFrame = requestAnimationFrame(() => { this.pinchFrame = null; try { if (this.pinchPreviewLayout) { this.pinchPreviewLayout.stepZoom(this.pinchFrameScale); app.sectionContainer.requestReDraw(); } } catch (error) { console.warn('pinch preview failed', error); this.cancelPinchPreview(); } });
        } catch (error) { console.warn('pinch frame failed', error); this.cancelPinchPreview(); }
      }
    }
    finishPinchPreview(zoom) {
      const layout = this.pinchPreviewLayout;
      let clean = true; const safe = fn => { try { fn(); } catch (error) { clean = false; console.warn('pinch cleanup failed', error); } };
      if (this.pinchFrame) { safe(() => cancelAnimationFrame(this.pinchFrame)); this.pinchFrame = null; }
      if (this.pinchCancel) { const listener = this.pinchCancel; this.pinchCancel = null; safe(() => app.sectionContainer.canvas.removeEventListener('touchcancel', listener)); safe(() => window.removeEventListener('blur', listener)); safe(() => window.removeEventListener('pagehide', listener)); }
      if (this.pinchVisibility) { const listener = this.pinchVisibility; this.pinchVisibility = null; safe(() => document.removeEventListener('visibilitychange', listener)); }
      if (layout) {
        let layer, painter, tiles;
        safe(() => { layer = app.map._docLayer; painter = layer && layer._painter; });
        safe(() => { tiles = app.sectionContainer.getSectionWithName(app.CSections.Tiles.name); });
        safe(() => { if (painter) painter._inZoomAnim = false; });
        safe(() => { if (tiles) tiles.sectionProperties.effectiveTwipsToPixels = void 0; });
        safe(() => { if (tiles && tiles.dropVectorZoomSnapshot) tiles.dropVectorZoomSnapshot(); });
        safe(() => app.sectionContainer.setInZoomAnimation(false));
        safe(() => { if (layer && layer._cursorMarker && app.file.textCursor.visible) layer._cursorMarker.setOpacity(1); });
        safe(() => { const input = app.map._textInput; if (input && input._cursorHandler) input._cursorHandler.setOpacity(1); });
        safe(() => Ii.showHandles());
        safe(() => Un.updateVisibilities());
        safe(() => { if (layer && layer._annotations && layer._annotations.update) setTimeout(() => layer._annotations.update(), 250); });
        safe(() => app.sectionContainer.requestReDraw());
      }
      if (clean) this.pinchPreviewLayout = null;
      return clean;
    }
    cancelPinchPreview() { this.pinchCancelled = true; this.finishPinchPreview(this.pinchStartZoom); this.pinchStartDistance = null; this.pinchTargetZoom = null; this.pinchAnchor = null; this.pinchAnchorOnCanvas = null; }
    onRemove() { this.cancelPinchPreview(); }
    onMultiTouchEnd(e) {
      try {
        if (this.pinchTargetZoom !== null && this.pinchAnchor) {
          const target = app.map._limitZoom(this.pinchTargetZoom - this.pinchStartZoom > 0 ? Math.ceil(this.pinchTargetZoom) : Math.floor(this.pinchTargetZoom));
          const clean = this.pinchPreviewLayout ? this.finishPinchPreview(this.pinchStartZoom) : true;
          if (clean) this.zoomTo(target, this.pinchAnchor, false, this.pinchAnchorOnCanvas ?? void 0);
        } else this.finishPinchPreview(this.pinchStartZoom);
      } finally { this.pinchStartDistance = null; this.pinchTargetZoom = null; this.pinchAnchor = null; this.pinchAnchorOnCanvas = null; }
    }`;
  return source.slice(0, begin) + replacement + source.slice(finish);
}
module.exports = { patch };
if (require.main === module) {
  const [input, output] = process.argv.slice(2);
  if (!input || !output || path.resolve(input) === path.resolve(output) || fs.existsSync(output)) throw Error('New separate output required');
  fs.writeFileSync(output, patch(fs.readFileSync(input, 'utf8')), { flag: 'wx' });
}
