// Renders LiquidDesktop's login-screen wallpaper ("Alpine Lake", peaks, the night version) to PNG files for the
// Lumen boot screen, with LiquidDesktop's own drawing code (renderer/js/wallpaper/wallpapers.js), so the boot screen
// and the login screen show the same picture. Run by tools/make-branding.sh:
//   electron tools/render-wallpaper <LiquidDesktop checkout> <out dir> <name>=<width>x<height> …
const { app, BrowserWindow } = require('electron');
const fs = require('fs');
const path = require('path');
// (the arguments after this app's folder; Chromium's own switches can come before it)
const at = process.argv.findIndex((a) => { try { return path.resolve(a) === __dirname; } catch { return false; } });
const [lde, out, ...sizes] = process.argv.slice(at + 1).filter((a) => !a.startsWith('--'));
app.disableHardwareAcceleration();
process.on('unhandledRejection', (e) => { console.error(e); app.exit(1); });
app.whenReady().then(async () => {
  const win = new BrowserWindow({ show: false, webPreferences: { offscreen: true } });
  const mod = 'file://' + path.resolve(lde, 'renderer/js/wallpaper/wallpapers.js');
  await win.loadFile(path.join(__dirname, 'page.html'));
  for (const s of sizes) {
    const [name, dim] = s.split('=');
    const [w, h] = dim.split('x').map(Number);
    const url = await win.webContents.executeJavaScript(`(async () => {
      const m = await import(${JSON.stringify(mod)});
      // (it encodes JPEG; the boot screen needs PNG)
      const orig = HTMLCanvasElement.prototype.toDataURL;
      HTMLCanvasElement.prototype.toDataURL = function () { return orig.call(this, 'image/png'); };
      try { return m.renderWallpaper('peaks', ${w}, ${h}, true); } finally { HTMLCanvasElement.prototype.toDataURL = orig; }
    })()`);
    fs.writeFileSync(path.join(out, name + '.png'), Buffer.from(url.split(',')[1], 'base64'));
    console.log(`${name}.png ${w}x${h}`);
  }
  app.quit();
});
