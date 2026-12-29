import { parseShareIntent } from "../utils";

jest.mock("../useShareIntent", () => ({
  SHAREINTENT_DEFAULTVALUE: {
    files: null,
    text: null,
    webUrl: null,
    type: null,
  },
}));

describe("parseShareIntent", () => {
  it.each([null, undefined, "", 17])(
    "handles a missing runtime MIME value: %p",
    (mimeType) => {
      const result = parseShareIntent(
        {
          files: [
            {
              contentUri: "content://provider/recipe.bin",
              mimeType,
            },
          ],
        } as never,
        { debug: false },
      );

      expect(result.type).toBe("file");
      expect(result.files?.[0]?.mimeType).toBe("application/octet-stream");
    },
  );

  it("ignores null file entries", () => {
    const result = parseShareIntent(
      {
        files: [
          null,
          {
            contentUri: "content://provider/photo.jpg",
            mimeType: "image/jpeg",
          },
        ],
      } as never,
      { debug: false },
    );

    expect(result.type).toBe("media");
    expect(result.files).toHaveLength(1);
  });

  it("does not classify an empty file list as media", () => {
    const result = parseShareIntent({ files: [] } as never, { debug: false });

    expect(result.type).toBe("file");
  });

  describe("mixed content", () => {
    const photo = { contentUri: "content://p/a.jpg", mimeType: "image/jpeg" };
    const document = {
      contentUri: "content://p/a.pdf",
      mimeType: "application/pdf",
    };
    const options = { debug: false };

    it("android: keeps the caption shared with a photo", () => {
      const result = parseShareIntent(
        { type: "file", files: [photo], text: "My caption" } as never,
        options,
      );
      expect(result.type).toBe("media");
      expect(result.files).toHaveLength(1);
      expect(result.text).toBe("My caption");
      expect(result.webUrl).toBeNull();
    });

    it("android: keeps the link shared with a file", () => {
      const result = parseShareIntent(
        {
          type: "file",
          files: [document],
          text: "Look https://example.com/a",
          meta: { title: "My title" },
        } as never,
        options,
      );
      expect(result.type).toBe("file");
      expect(result.webUrl).toBe("https://example.com/a");
      expect(result.meta?.title).toBe("My title");
    });

    it("android: ignores null files when only a text is shared", () => {
      const result = parseShareIntent(
        {
          type: "text",
          files: null,
          text: "Hello",
          meta: { title: null },
        } as never,
        options,
      );
      expect(result).toMatchObject({
        type: "text",
        text: "Hello",
        files: null,
      });
    });

    it("ios: keeps the photo, the text and the link", () => {
      const result = parseShareIntent(
        JSON.stringify({
          type: "media",
          files: [{ path: "file:///a.jpg", mimeType: "image/jpeg" }],
          weburls: [{ url: "https://example.com/a", meta: "" }],
          text: "My caption",
        }),
        options,
      );
      expect(result.type).toBe("media");
      expect(result.files).toHaveLength(1);
      expect(result.webUrl).toBe("https://example.com/a");
      expect(result.text).toBe("My caption\nhttps://example.com/a");
    });

    it("ios: keeps the link when a text is shared with it", () => {
      const result = parseShareIntent(
        JSON.stringify({
          type: "weburl",
          weburls: [{ url: "https://example.com/a", meta: "" }],
          text: "A nice product",
        }),
        options,
      );
      expect(result.type).toBe("weburl");
      expect(result.webUrl).toBe("https://example.com/a");
      expect(result.text).toBe("A nice product\nhttps://example.com/a");
    });

    it("ios: does not repeat a link already present in the text", () => {
      const result = parseShareIntent(
        JSON.stringify({
          type: "weburl",
          weburls: [{ url: "https://example.com/a", meta: "" }],
          text: "Look https://example.com/a",
        }),
        options,
      );
      expect(result.text).toBe("Look https://example.com/a");
    });

    it("ios: prefers the web url sent with metadata", () => {
      const result = parseShareIntent(
        JSON.stringify({
          type: "weburl",
          weburls: [
            { url: "https://example.com/a", meta: "" },
            { url: "https://example.com/a", meta: '{"og:title":"My page"}' },
          ],
        }),
        options,
      );
      expect(result.text).toBe("https://example.com/a");
      expect(result.meta?.["og:title"]).toBe("My page");
      expect(result.files).toBeNull();
    });
  });
});
