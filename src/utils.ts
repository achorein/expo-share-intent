import Constants from "expo-constants";
import { createURL } from "expo-linking";

import type {
  AndroidShareIntent,
  IosShareIntent,
  NativeShareIntentFile,
  ShareIntent,
  ShareIntentFile,
  ShareIntentOptions,
} from "./ExpoShareIntentModule.types";
import { SHAREINTENT_DEFAULTVALUE } from "./useShareIntent";

export const getScheme = (options?: ShareIntentOptions) => {
  if (options?.scheme !== undefined) {
    options?.debug &&
      console.debug("expoShareIntent[scheme] from option:", options.scheme);
    return options.scheme;
  }
  if (Constants.expoConfig?.scheme) {
    let updatedScheme = Constants.expoConfig?.scheme;
    if (Array.isArray(Constants.expoConfig?.scheme)) {
      updatedScheme = updatedScheme[0] as string;
      options?.debug &&
        console.debug(
          `expoShareIntent[scheme] from expoConfig: multiple scheme detected (${Constants.expoConfig?.scheme.join(",")}), using:${updatedScheme}`,
        );
    } else {
      options?.debug &&
        console.debug(
          "expoShareIntent[scheme] from expoConfig:",
          updatedScheme,
        );
    }
    return updatedScheme;
  }
  const deepLinkUrl = createURL("dataUrl=");
  const extracted = deepLinkUrl.match(/^([^:]+)/gi)?.[0] || null;
  options?.debug &&
    console.debug(
      "expoShareIntent[scheme] from linking url:",
      deepLinkUrl,
      extracted,
    );
  return extracted;
};

export const getShareExtensionKey = (options?: ShareIntentOptions) => {
  const scheme = getScheme(options);
  return `${scheme}ShareKey`;
};

// const IOS_SHARE_TYPE_MAPPING = {
//   0: "media",
//   1: "text",
//   2: "weburl",
//   3: "file",
// };

export function parseJson<T>(
  value: string,
  defaultValue: T | null = null,
): T | null {
  try {
    return JSON.parse(value) as T;
  } catch (e) {
    console.debug(e);
    return defaultValue;
  }
}

/**
 * Try to find a web url in a raw text
 */
const findWebUrl = (text: string | null): string | null =>
  text
    ?.match(
      /[(http(s)?)://(www.)?-a-zA-Z0-9@:%._+~#=]{2,256}\.[a-z]{2,6}\b([-a-zA-Z0-9@:%_+.~#?&//=]*)/gi,
    )
    ?.find((link) => link.startsWith("http")) || null;

/**
 * Keep only valid files (some values can be empty) and use the same format for both platforms
 */
const parseFiles = (
  files: (NativeShareIntentFile | null)[] | null | undefined,
): ShareIntentFile[] | null =>
  files
    ? files
        .filter((file: any) => file && (file.path || file.contentUri))
        .map((file: any) => ({
          path:
            file.path ||
            (file.filePath ? `file://${file.filePath}` : null) ||
            file.contentUri ||
            null,
          mimeType:
            typeof file.mimeType === "string" && file.mimeType.trim()
              ? file.mimeType
              : "application/octet-stream",
          fileName: file.fileName || null,
          width: file.width ? Number(file.width) : null,
          height: file.height ? Number(file.height) : null,
          size: file.fileSize ? Number(file.fileSize) : null,
          duration: file.duration ? Number(file.duration) : null,
        }))
    : null;

/**
 * Files take precedence: a text or a web url shared with a file is still available
 * in `text` and `webUrl`
 */
const getType = (
  files: ShareIntentFile[] | null,
  webUrl: string | null,
  text: string | null,
): ShareIntent["type"] => {
  if (files?.length) {
    const isMedia = files.every(
      ({ mimeType }) =>
        mimeType.startsWith("image/") || mimeType.startsWith("video/"),
    );
    return isMedia ? "media" : "file";
  }
  if (webUrl) return "weburl";
  return text ? "text" : "file";
};

export const parseShareIntent = (
  value: string | AndroidShareIntent,
  options: ShareIntentOptions,
): ShareIntent => {
  let result = SHAREINTENT_DEFAULTVALUE;
  if (!value) return result;
  let shareIntent: IosShareIntent | AndroidShareIntent | null;
  // ios native module send a raw string of the json, try to parse it
  if (typeof value === "string") {
    shareIntent = parseJson<IosShareIntent>(value); // iOS
  } else {
    shareIntent = value; // Android
  }

  // WEB URL (ios): prefer the one with metadata, sent by the webpage preprocessing
  const weburls = (shareIntent as IosShareIntent | null)?.weburls || [];
  const weburl = weburls.find((item) => item.meta) || weburls[0];

  // TEXT: always contains the web url, as android apps already do
  let text = shareIntent?.text || null;
  if (weburl && !text?.includes(weburl.url)) {
    text = text ? `${text}\n${weburl.url}` : weburl.url;
  }
  const webUrl = weburl?.url || findWebUrl(text);

  // FILES: can be shared with a text and/or a web url
  const files = parseFiles(shareIntent?.files);

  result = {
    ...SHAREINTENT_DEFAULTVALUE,
    type: getType(files, webUrl, text),
    text,
    webUrl,
    files,
    meta: weburl
      ? parseJson<Record<string, string>>(weburl.meta, {})
      : { title: shareIntent?.meta?.title ?? undefined },
  };
  options.debug &&
    console.debug("useShareIntent[parsed] ", JSON.stringify(result, null, 2));
  return result;
};
