#!/usr/bin/env bash
set -euo pipefail
PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"
: "${CAPTURE_URL:?Set CAPTURE_URL to the exact preview URL.}"
: "${CAPTURE_DIR:?Set CAPTURE_DIR to the evidence output directory.}"
/usr/bin/time -p mkdir -p "$CAPTURE_DIR"
/usr/bin/time -p node - "$CAPTURE_URL" "$CAPTURE_DIR" <<'NODE'
const { createRequire } = require('node:module')
const { join } = require('node:path')
const runtime = join(process.env.HOME, '.local/share/omgithub-playwright')
const requireFromRuntime = createRequire(join(runtime, 'package.json'))
const { chromium } = requireFromRuntime('playwright')
const [url, output] = process.argv.slice(2)
let browser
let exitCode = 1
const transient = error => {
  error.exitCode = 75
  return error
}

;(async () => {
  try {
    try {
      browser = await chromium.launch({
        headless: true,
        executablePath: process.env.CAPTURE_CHROMIUM || '/usr/bin/chromium',
        timeout: 30000,
        args: ['--no-sandbox', '--disable-dev-shm-usage']
      })
    } catch (error) {
      throw transient(error)
    }

    for (const [name, width, height] of [['desktop', 1440, 900], ['mobile', 390, 844]]) {
      const page = await browser.newPage({ viewport: { width, height }, deviceScaleFactor: 1 })
      const pageErrors = []
      page.on('pageerror', error => pageErrors.push(error.message))
      let response
      try {
        response = await page.goto(url, { waitUntil: 'load', timeout: 45000 })
      } catch (error) {
        throw transient(error)
      }
      if (!response) throw transient(new Error(`No navigation response for ${url}`))
      if (!response.ok()) {
        const status = response.status()
        const error = new Error(`Preview returned HTTP ${status}: ${url}`)
        if (status === 408 || status === 429 || status >= 500) throw transient(error)
        throw error
      }
      try {
        await page.locator('body').waitFor({ state: 'visible', timeout: 15000 })
        await page.locator('canvas').waitFor({ state: 'visible', timeout: 15000 })
        await page.waitForFunction(() => {
          const canvas = document.querySelector('canvas')
          return canvas && canvas.width > 0 && canvas.height > 0 && document.fonts.status === 'loaded'
        }, { timeout: 15000 })
        const play = page.locator('#play')
        if (await play.count()) await play.click({ timeout: 5000 })
        await page.waitForTimeout(1100)
        if (pageErrors.length) throw new Error(`JavaScript rendering error: ${pageErrors.join('; ')}`)
        const rendered = await page.evaluate(() => {
          const canvas = document.querySelector('canvas')
          const box = canvas?.getBoundingClientRect()
          return Boolean(canvas && box && box.width > 0 && box.height > 0 && document.body.innerText.trim())
        })
        if (!rendered) throw new Error(`Rendered content is missing in ${name} view.`)
        await page.screenshot({ path: join(output, `final-${name}.png`), timeout: 30000 })
        console.log(`Captured ${name} view from ${url}`)
      } catch (error) {
        if (error.name === 'TimeoutError' && !browser.isConnected()) throw transient(error)
        throw error
      } finally {
        await page.close().catch(() => {})
      }
    }
    exitCode = 0
  } catch (error) {
    if (error.exitCode === 75) exitCode = 75
    console.error(error)
  } finally {
    if (browser) {
      try { await browser.close() }
      catch (error) {
        console.error(error)
        if (exitCode === 0) exitCode = 75
      }
    }
    process.exitCode = exitCode
  }
})()
NODE
