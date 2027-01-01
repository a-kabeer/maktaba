import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { chromium } from 'playwright';

const BASE_URL = process.env.MKB_WEB_URL ?? 'http://127.0.0.1:3000';
const SCREENSHOT_DIR = process.env.MKB_SCREENSHOT_DIR ?? '';

const MOCK_CATALOG_BOOKS = {
  manifest_version: 1,
  books: [
    {
      book_id: 'ur-seerah-001',
      edition_id: 'ed-01',
      version: 1,
      title: 'سیرتِ طیبہ',
      language: 'ur',
      rtl_script: 'Arab',
      book_format: 'hybrid_pdf_unicode',
      is_print_verified: false,
      print_parity_status: 'NOT_VERIFIED',
      author_name: 'مولانا شبلی نعمانی',
      category_name: 'سیرت و تاریخ',
      edition_label: 'طبع اول ۱۴۴۵ھ',
      publisher_id: 'pub-darul-musannifin',
      publisher_name: 'دار المصنفین شبلی اکیڈمی',
      rights_status: 'public_domain',
      volume_count: 2,
      page_count: 420,
      excerpt: 'نبی کریم ﷺ کی حیاتِ طیبہ کا مستند علمی مطالعہ۔',
      db_artifact: null,
      pdf_artifact: null,
    },
    {
      book_id: 'ar-fiqh-002',
      edition_id: 'ed-01',
      version: 1,
      title: 'الهداية في شرح بداية المبتدي',
      language: 'ar',
      rtl_script: 'Arab',
      book_format: 'unicode',
      is_print_verified: false,
      author_name: null,
      category_name: null,
      edition_label: 'الطبعة الثانية',
      publisher_id: 'pub-bushra',
      publisher_name: 'مكتبة البشرى',
      rights_status: 'public_domain',
      volume_count: 4,
      page_count: 1120,
      excerpt: 'كتاب الطهارة وأحكام الوضوء والغسل.',
      db_artifact: null,
      pdf_artifact: null,
    },
  ],
};

async function attachApiMocks(page) {
  await page.route('**/health', async (route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify({
        status: 'ok',
        database: 'connected',
        time_utc: '2026-12-31T00:00:00Z',
      }),
    });
  });

  await page.route('**/api/v1/catalog/books', async (route) => {
    await route.fulfill({
      status: 200,
      contentType: 'application/json',
      body: JSON.stringify(MOCK_CATALOG_BOOKS),
    });
  });
}

async function runViewportSuite(browser, name, viewport, openViaKeyboard) {
  const context = await browser.newContext({ viewport, locale: 'ur-PK' });
  const page = await context.newPage();
  const consoleErrors = [];
  const pageErrors = [];

  page.on('console', (msg) => {
    if (msg.type() === 'error') {
      consoleErrors.push(msg.text());
    }
  });
  page.on('pageerror', (err) => {
    pageErrors.push(String(err));
  });

  await attachApiMocks(page);
  await page.goto(BASE_URL, { waitUntil: 'networkidle' });

  // Wait for mocked catalog book card to render
  await page.getByText('سیرتِ طیبہ').first().waitFor({ state: 'visible' });

  // 1. Open Book Chooser Modal (F10 on desktop, toolbar button on mobile)
  if (openViaKeyboard) {
    await page.keyboard.press('F10');
  } else {
    await page.getByRole('button', { name: 'انتخاب' }).click();
  }

  const chooser = page.getByTestId('book-chooser-modal');
  await chooser.waitFor({ state: 'visible' });

  const searchInput = page.getByTestId('book-chooser-search');
  const scopeSelect = page.getByTestId('book-chooser-scope');

  // Verify title-only scope ignores author
  await scopeSelect.selectOption('title');
  await searchInput.fill('شبلی نعمانی');
  await page.getByText('کوئی کتاب نہیں ملی۔').waitFor({ state: 'visible' });

  // Verify title+author scope matches author_name
  await scopeSelect.selectOption('title_author');
  await chooser.getByTestId('book-chooser-option').first().waitFor({ state: 'visible' });
  assert.equal(await chooser.getByTestId('book-chooser-option').count(), 1);
  assert.match(
    await chooser.getByTestId('book-chooser-preview').innerText(),
    /مولانا شبلی نعمانی/,
  );

  // Verify title+author+card scope matches publisher/excerpt
  await scopeSelect.selectOption('title_author_card');
  await searchInput.fill('مكتبة البشرى');
  assert.equal(await chooser.getByTestId('book-chooser-option').count(), 1);
  assert.match(
    await chooser.getByTestId('book-chooser-preview').innerText(),
    /مصنف: —/,
  );

  // Clear filter and verify keyboard navigation + fail-closed badge
  await searchInput.fill('');
  assert.equal(await chooser.getByTestId('book-chooser-option').count(), 2);
  await searchInput.focus();
  await page.keyboard.press('ArrowDown');
  const secondSelected = await chooser
    .getByTestId('book-chooser-option')
    .nth(1)
    .getAttribute('aria-selected');
  assert.equal(secondSelected, 'true');

  if (SCREENSHOT_DIR) {
    fs.mkdirSync(SCREENSHOT_DIR, { recursive: true });
    await page.screenshot({
      path: path.join(SCREENSHOT_DIR, `mkb59-${name}-chooser.png`),
      fullPage: false,
    });
  }

  // Close chooser with Escape
  await page.keyboard.press('Escape');
  await chooser.waitFor({ state: 'hidden' });

  // 2. Open Book Info Card Drawer and verify metadata + fail-closed verification badge
  await page.getByRole('button', { name: 'کتاب کا تعارف' }).first().click();
  const drawer = page.getByTestId('book-info-drawer');
  await drawer.waitFor({ state: 'visible' });
  const drawerText = await drawer.innerText();
  assert.match(drawerText, /مولانا شبلی نعمانی/);
  assert.match(drawerText, /سیرت و تاریخ/);
  assert.match(drawerText, /دار المصنفین شبلی اکیڈمی/);
  assert.match(drawerText, /ترقيم رقمي/);

  if (SCREENSHOT_DIR) {
    await page.screenshot({
      path: path.join(SCREENSHOT_DIR, `mkb59-${name}-drawer.png`),
      fullPage: false,
    });
  }

  await page.keyboard.press('Escape');
  await drawer.waitFor({ state: 'hidden' });

  assert.deepEqual(consoleErrors, [], `${name} had console errors: ${consoleErrors.join('; ')}`);
  assert.deepEqual(pageErrors, [], `${name} had page errors: ${pageErrors.join('; ')}`);

  await context.close();
}

const browser = await chromium.launch();
try {
  await runViewportSuite(browser, 'desktop', { width: 1440, height: 900 }, true);
  await runViewportSuite(browser, 'mobile', { width: 390, height: 844 }, false);
  console.log('Playwright MKB-59 desktop + mobile suite PASSED (0 console errors).');
} finally {
  await browser.close();
}
