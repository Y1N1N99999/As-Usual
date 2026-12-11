export type ImageJob = { bytes?: Uint8Array; mime?: string; text?: string; page: number };

export function jobsForImage(bytes: Uint8Array, mime: string): ImageJob[] {
  return [{ bytes, mime, page: 0 }];
}

/** 一份 PDF 的每一页都变成一个识别任务。画成图片时按页；只有文字时也按页，不并进第一页。 */
export function jobsForRenderedPdf(images: Uint8Array[], texts: string[]): ImageJob[] {
  if (images.length) {
    return images.map((bytes) => ({ bytes, mime: 'image/jpeg', page: 0 }));
  }
  return texts.filter((text) => text.trim()).map((text) => ({ text, page: 0 }));
}
