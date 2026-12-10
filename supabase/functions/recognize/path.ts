/** 原件路径是 所有者 uuid / 家人 uuid / 文件名。两段都必须是 36 位。 */
export const ORIGINAL_PATH = /^[0-9a-f-]{36}\/[0-9a-f-]{36}\/[^/]+\.(jpg|jpeg|png|webp|pdf)$/i;
