// Test OCR hóa đơn nhập kho:
//   node --test supabase/functions/owner-assistant/ocr_test.ts
import { test } from "node:test";
import assert from "node:assert/strict";
import { ocrInvoice, parseOcrRequest } from "./ocr.ts";
import { LlmBusyError } from "./llm/types.ts";

test("parseOcrRequest kiểm tra mode, mime_type và kích thước ảnh", () => {
  assert.equal(parseOcrRequest({ mode: "chat" }), null);
  assert.equal(parseOcrRequest({ mode: "ocr_invoice", image_base64: "" }), null);
  assert.equal(
    parseOcrRequest({ mode: "ocr_invoice", image_base64: "abc", mime_type: "application/pdf" }),
    null,
  );
  const ok = parseOcrRequest({
    mode: "ocr_invoice",
    image_base64: "AQID",
    mime_type: "image/jpg",
    ingredients: [{ id: "i1", name: "Sữa tươi", unit: "ml" }],
  });
  assert.ok(ok);
  assert.equal(ok.mimeType, "image/jpeg");
  assert.equal(ok.ingredients.length, 1);
});

test("ocrInvoice gửi inlineData và lọc chỉ giữ ingredient_id hợp lệ", async () => {
  const fetchFn = (() =>
    Promise.resolve(
      new Response(
        JSON.stringify({
          candidates: [{
            content: {
              parts: [{
                text: JSON.stringify({
                  supplier_name: "Công ty Sữa",
                  note: "HD-01",
                  shipping_fee: 15000,
                  lines: [
                    { raw_name: "Sữa tươi", ingredient_id: "i1", qty: 1000, unit_price: 30, unit: "ml" },
                    { raw_name: "Đường", ingredient_id: "id_bia", qty: 500, unit_price: 20, unit: "g" },
                    { raw_name: "Lỗi", ingredient_id: null, qty: 0, unit_price: null, unit: null },
                  ],
                }),
              }],
            },
          }],
        }),
        { status: 200 },
      ),
    )) as typeof fetch;

  const out = await ocrInvoice({
    req: {
      imageBase64: "AQID",
      mimeType: "image/png",
      ingredients: [{ id: "i1", name: "Sữa tươi", unit: "ml" }],
    },
    env: { GEMINI_API_KEY: "test-key" },
    fetchFn,
  });

  assert.equal(out.supplier_name, "Công ty Sữa");
  assert.equal(out.shipping_fee, 15000);
  assert.equal(out.lines.length, 2);
  assert.equal(out.lines[0].ingredient_id, "i1");
  assert.equal(out.lines[1].ingredient_id, null);
});

test("ocrInvoice 429 → LlmBusyError", async () => {
  const fetchFn = (() => Promise.resolve(new Response("{}", { status: 429 }))) as typeof fetch;
  await assert.rejects(
    ocrInvoice({
      req: { imageBase64: "AQID", mimeType: "image/jpeg", ingredients: [] },
      env: { GEMINI_API_KEY: "test-key" },
      fetchFn,
    }),
    LlmBusyError,
  );
});
