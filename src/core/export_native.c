// SPDX-FileCopyrightText: 2026 Antonio De Gaetano <antux912012@users.noreply.github.com>
// SPDX-License-Identifier: Apache-2.0

#include "export_native.h"

#include <cairo.h>
#include <cairo-pdf.h>
#include <gio/gio.h>
#include <glib/gstdio.h>
#include <pango/pangocairo.h>
#include <stdio.h>
#include <string.h>
#include <zlib.h>

/* =========================================================================
 * 1. Zero-Dependency OASIS OpenDocument ZIP Packager (PKZIP + zlib)
 * ========================================================================= */

typedef struct {
    char    *name;
    guint32  crc;
    guint32  comp_size;
    guint32  uncomp_size;
    guint16  method;
    guint32  local_offset;
} ZipEntryMeta;

static void
write_le16 (guint8 *buf, guint16 v)
{
    buf[0] = (guint8) (v & 0xFF);
    buf[1] = (guint8) ((v >> 8) & 0xFF);
}

static void
write_le32 (guint8 *buf, guint32 v)
{
    buf[0] = (guint8) (v & 0xFF);
    buf[1] = (guint8) ((v >> 8) & 0xFF);
    buf[2] = (guint8) ((v >> 16) & 0xFF);
    buf[3] = (guint8) ((v >> 24) & 0xFF);
}

static gboolean
raw_deflate_bytes (const guint8  *in_data,
                   gsize          in_len,
                   guint8       **out_data,
                   gsize         *out_len)
{
    if (in_len > G_MAXUINT32) {
        return FALSE;
    }

    z_stream zs;
    memset (&zs, 0, sizeof (zs));
    if (deflateInit2 (&zs, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY) != Z_OK) {
        return FALSE;
    }

    uLong bound = deflateBound (&zs, (uLong) in_len);
    if (bound > G_MAXUINT32) {
        deflateEnd (&zs);
        return FALSE;
    }
    guint8 *buf = g_malloc (bound > 0 ? bound : 16);

    zs.next_in = (Bytef *) in_data;
    zs.avail_in = (uInt) in_len;
    zs.next_out = buf;
    zs.avail_out = (uInt) bound;

    int rc = deflate (&zs, Z_FINISH);
    deflateEnd (&zs);

    if (rc != Z_STREAM_END) {
        g_free (buf);
        return FALSE;
    }

    *out_data = buf;
    *out_len = (gsize) zs.total_out;
    return TRUE;
}

static gboolean
write_zip_entry (FILE         *fp,
                 const char   *name,
                 const char   *data,
                 gboolean      compress,
                 ZipEntryMeta *meta)
{
    gsize name_len = strlen (name);
    gsize raw_len = strlen (data);
    if (name_len > G_MAXUINT16 || raw_len > G_MAXUINT32) {
        return FALSE;
    }

    guint32 crc = (guint32) crc32 (0L, (const Bytef *) data, (uInt) raw_len);

    g_autofree guint8 *comp_buf = NULL;
    const guint8 *payload = (const guint8 *) data;
    gsize payload_len = raw_len;
    guint16 method = 0;

    if (compress && raw_len > 0) {
        gsize clen = 0;
        if (raw_deflate_bytes ((const guint8 *) data, raw_len, &comp_buf, &clen) && clen < raw_len) {
            payload = comp_buf;
            payload_len = clen;
            method = 8;
        }
    }

    if (payload_len > G_MAXUINT32) {
        return FALSE;
    }

    long offset = ftell (fp);
    if (offset < 0 || (guint64) offset > G_MAXUINT32) {
        return FALSE;
    }

    guint8 hdr[30];
    memset (hdr, 0, sizeof (hdr));
    write_le32 (hdr + 0, 0x04034B50U);
    write_le16 (hdr + 4, 20);
    write_le16 (hdr + 6, 0x0800); /* UTF-8 */
    write_le16 (hdr + 8, method);
    write_le32 (hdr + 14, crc);
    write_le32 (hdr + 18, (guint32) payload_len);
    write_le32 (hdr + 22, (guint32) raw_len);
    write_le16 (hdr + 26, (guint16) name_len);

    if (fwrite (hdr, 1, sizeof (hdr), fp) != sizeof (hdr) ||
        fwrite (name, 1, name_len, fp) != name_len ||
        (payload_len > 0 && fwrite (payload, 1, payload_len, fp) != payload_len)) {
        return FALSE;
    }

    meta->name = g_strdup (name);
    meta->crc = crc;
    meta->comp_size = (guint32) payload_len;
    meta->uncomp_size = (guint32) raw_len;
    meta->method = method;
    meta->local_offset = (guint32) offset;
    return TRUE;
}

gboolean
imladris_export_write_oasis_zip (const char  *output_path,
                                 const char  *mimetype,
                                 const char  *content_xml,
                                 const char  *styles_xml,
                                 const char  *manifest_xml,
                                 GError     **error)
{
    if (output_path == NULL || mimetype == NULL || content_xml == NULL ||
        styles_xml == NULL || manifest_xml == NULL) {
        g_set_error (error, G_IO_ERROR, G_IO_ERROR_INVALID_ARGUMENT,
                     "Invalid NULL argument passed to ODT ZIP writer");
        return FALSE;
    }

    FILE *fp = fopen (output_path, "wb");
    if (fp == NULL) {
        g_set_error (error, G_IO_ERROR, G_IO_ERROR_FAILED,
                     "Could not open %s for writing", output_path);
        return FALSE;
    }

    ZipEntryMeta entries[4];
    memset (entries, 0, sizeof (entries));

    gboolean ok = TRUE;
    ok = ok && write_zip_entry (fp, "mimetype", mimetype, FALSE, &entries[0]);
    ok = ok && write_zip_entry (fp, "content.xml", content_xml, TRUE, &entries[1]);
    ok = ok && write_zip_entry (fp, "styles.xml", styles_xml, TRUE, &entries[2]);
    ok = ok && write_zip_entry (fp, "META-INF/manifest.xml", manifest_xml, TRUE, &entries[3]);

    long cd_offset = ftell (fp);
    if (cd_offset < 0) {
        ok = FALSE;
    }

    for (int i = 0; i < 4 && ok; i++) {
        gsize name_len = strlen (entries[i].name);
        guint8 cd[46];
        memset (cd, 0, sizeof (cd));
        write_le32 (cd + 0, 0x02014B50U);
        write_le16 (cd + 4, 20);
        write_le16 (cd + 6, 20);
        write_le16 (cd + 8, 0x0800);
        write_le16 (cd + 10, entries[i].method);
        write_le32 (cd + 16, entries[i].crc);
        write_le32 (cd + 20, entries[i].comp_size);
        write_le32 (cd + 24, entries[i].uncomp_size);
        write_le16 (cd + 28, (guint16) name_len);
        write_le32 (cd + 42, entries[i].local_offset);

        if (fwrite (cd, 1, sizeof (cd), fp) != sizeof (cd) ||
            fwrite (entries[i].name, 1, name_len, fp) != name_len) {
            ok = FALSE;
        }
    }

    long cd_end = ftell (fp);
    if (ok && cd_end >= cd_offset &&
        (guint64) cd_offset <= G_MAXUINT32 &&
        (guint64) (cd_end - cd_offset) <= G_MAXUINT32) {
        guint8 eocd[22];
        memset (eocd, 0, sizeof (eocd));
        write_le32 (eocd + 0, 0x06054B50U);
        write_le16 (eocd + 8, 4);
        write_le16 (eocd + 10, 4);
        write_le32 (eocd + 12, (guint32) (cd_end - cd_offset));
        write_le32 (eocd + 16, (guint32) cd_offset);
        if (fwrite (eocd, 1, sizeof (eocd), fp) != sizeof (eocd)) {
            ok = FALSE;
        }
    } else {
        ok = FALSE;
    }

    for (int i = 0; i < 4; i++) {
        g_free (entries[i].name);
    }
    if (fclose (fp) != 0) {
        ok = FALSE;
    }

    if (!ok) {
        g_unlink (output_path);
        g_set_error (error, G_IO_ERROR, G_IO_ERROR_FAILED,
                     "Failed to write OASIS OpenDocument ZIP container to %s", output_path);
    }
    return ok;
}

gboolean
imladris_export_write_zip_entries (const char  *output_path,
                                   const char **entry_names,
                                   const char **entry_contents,
                                   int          entry_count,
                                   GError     **error)
{
    if (output_path == NULL || entry_names == NULL || entry_contents == NULL || entry_count <= 0) {
        g_set_error (error, G_IO_ERROR, G_IO_ERROR_INVALID_ARGUMENT,
                     "Invalid argument passed to ZIP entries writer");
        return FALSE;
    }

    FILE *fp = fopen (output_path, "wb");
    if (fp == NULL) {
        g_set_error (error, G_IO_ERROR, G_IO_ERROR_FAILED,
                     "Could not open %s for writing", output_path);
        return FALSE;
    }

    ZipEntryMeta *entries = g_new0 (ZipEntryMeta, (gsize) entry_count);
    gboolean ok = TRUE;

    for (int i = 0; i < entry_count && ok; i++) {
        if (entry_names[i] == NULL || entry_contents[i] == NULL) {
            ok = FALSE;
            break;
        }
        ok = write_zip_entry (fp, entry_names[i], entry_contents[i], TRUE, &entries[i]);
    }

    long cd_offset = ftell (fp);
    if (cd_offset < 0) {
        ok = FALSE;
    }

    for (int i = 0; i < entry_count && ok; i++) {
        gsize name_len = strlen (entries[i].name);
        guint8 cd[46];
        memset (cd, 0, sizeof (cd));
        write_le32 (cd + 0, 0x02014B50U);
        write_le16 (cd + 4, 20);
        write_le16 (cd + 6, 20);
        write_le16 (cd + 8, 0x0800);
        write_le16 (cd + 10, entries[i].method);
        write_le32 (cd + 16, entries[i].crc);
        write_le32 (cd + 20, entries[i].comp_size);
        write_le32 (cd + 24, entries[i].uncomp_size);
        write_le16 (cd + 28, (guint16) name_len);
        write_le32 (cd + 42, entries[i].local_offset);

        if (fwrite (cd, 1, sizeof (cd), fp) != sizeof (cd) ||
            fwrite (entries[i].name, 1, name_len, fp) != name_len) {
            ok = FALSE;
        }
    }

    long cd_end = ftell (fp);
    if (ok && cd_end >= cd_offset &&
        (guint64) cd_offset <= G_MAXUINT32 &&
        (guint64) (cd_end - cd_offset) <= G_MAXUINT32) {
        guint8 eocd[22];
        memset (eocd, 0, sizeof (eocd));
        write_le32 (eocd + 0, 0x06054B50U);
        write_le16 (eocd + 8, (guint16) entry_count);
        write_le16 (eocd + 10, (guint16) entry_count);
        write_le32 (eocd + 12, (guint32) (cd_end - cd_offset));
        write_le32 (eocd + 16, (guint32) cd_offset);
        if (fwrite (eocd, 1, sizeof (eocd), fp) != sizeof (eocd)) {
            ok = FALSE;
        }
    } else {
        ok = FALSE;
    }

    for (int i = 0; i < entry_count; i++) {
        g_free (entries[i].name);
    }
    g_free (entries);

    if (fclose (fp) != 0) {
        ok = FALSE;
    }

    if (!ok) {
        g_unlink (output_path);
        g_set_error (error, G_IO_ERROR, G_IO_ERROR_FAILED,
                     "Failed to write ZIP container to %s", output_path);
    }
    return ok;
}

/* =========================================================================
 * 2. Native Cairo + Pango Report PDF Renderer (A4 Vector Typography)
 * ========================================================================= */

#define PDF_PAGE_W 595.28
#define PDF_PAGE_H 841.89
#define PDF_MARGIN_X 54.0
#define PDF_MARGIN_TOP 54.0
#define PDF_MARGIN_BOTTOM 54.0
#define PDF_CONTENT_W (PDF_PAGE_W - 2.0 * PDF_MARGIN_X)
#define PDF_CONTENT_BOTTOM (PDF_PAGE_H - PDF_MARGIN_BOTTOM)

typedef struct {
    cairo_surface_t *surface;
    cairo_t         *cr;
    PangoContext    *pango_ctx;
    double           y;
    int              page_num;
} PdfRenderCtx;

static PangoLayout *
pdf_create_layout (PdfRenderCtx *ctx)
{
    PangoLayout *layout = pango_layout_new (ctx->pango_ctx);
    pango_cairo_update_layout (ctx->cr, layout);
    return layout;
}

static void
pdf_draw_page_footer (PdfRenderCtx *ctx)
{
    PangoLayout *layout = pdf_create_layout (ctx);
    PangoFontDescription *fd = pango_font_description_from_string ("Sans 8.5");
    pango_layout_set_font_description (layout, fd);
    g_autofree char *label = g_strdup_printf ("Page %d", ctx->page_num);
    pango_layout_set_text (layout, label, -1);

    int tw = 0, th = 0;
    pango_layout_get_pixel_size (layout, &tw, &th);

    cairo_save (ctx->cr);
    cairo_set_source_rgb (ctx->cr, 0.45, 0.50, 0.58);
    cairo_move_to (ctx->cr, PDF_PAGE_W - PDF_MARGIN_X - tw, PDF_PAGE_H - 34.0);
    pango_cairo_show_layout (ctx->cr, layout);
    cairo_restore (ctx->cr);

    pango_font_description_free (fd);
    g_object_unref (layout);
}

static void
pdf_new_page (PdfRenderCtx *ctx)
{
    pdf_draw_page_footer (ctx);
    cairo_show_page (ctx->cr);
    ctx->page_num++;
    ctx->y = PDF_MARGIN_TOP;
}

static void
pdf_ensure_space (PdfRenderCtx *ctx, double needed_h)
{
    if (ctx->y + needed_h > PDF_CONTENT_BOTTOM && ctx->y > PDF_MARGIN_TOP + 1.0) {
        pdf_new_page (ctx);
    }
}

static void
append_markup_escaped_span (GString *out, const char *start, gsize len)
{
    g_autofree char *esc = g_markup_escape_text (start, (gssize) len);
    g_string_append (out, esc);
}

static char *
markdown_inline_to_pango (const char *text)
{
    if (text == NULL) {
        return g_strdup ("");
    }

    g_autofree char *owned_valid = NULL;
    const char *p = text;
    if (!g_utf8_validate (text, -1, NULL)) {
        owned_valid = g_utf8_make_valid (text, -1);
        p = owned_valid;
    }

    GString *out = g_string_new ("");
    const char *plain_start = p;

    while (*p != '\0') {
        if (p[0] == '*' && p[1] == '*') {
            const char *end = strstr (p + 2, "**");
            if (end != NULL && end > p + 2) {
                if (p > plain_start) {
                    append_markup_escaped_span (out, plain_start, (gsize) (p - plain_start));
                }
                g_autofree char *esc = g_markup_escape_text (p + 2, (gssize) (end - (p + 2)));
                g_string_append_printf (out, "<b>%s</b>", esc);
                p = end + 2;
                plain_start = p;
                continue;
            }
        }
        if (p[0] == '`') {
            const char *end = strchr (p + 1, '`');
            if (end != NULL && end > p + 1) {
                if (p > plain_start) {
                    append_markup_escaped_span (out, plain_start, (gsize) (p - plain_start));
                }
                g_autofree char *esc = g_markup_escape_text (p + 1, (gssize) (end - (p + 1)));
                g_string_append_printf (out, "<tt>%s</tt>", esc);
                p = end + 1;
                plain_start = p;
                continue;
            }
        }
        if (p[0] == '*' && p[1] != '*') {
            const char *end = strchr (p + 1, '*');
            if (end != NULL && end > p + 1) {
                if (p > plain_start) {
                    append_markup_escaped_span (out, plain_start, (gsize) (p - plain_start));
                }
                g_autofree char *esc = g_markup_escape_text (p + 1, (gssize) (end - (p + 1)));
                g_string_append_printf (out, "<i>%s</i>", esc);
                p = end + 1;
                plain_start = p;
                continue;
            }
        }

        p = g_utf8_next_char (p);
    }

    if (p > plain_start) {
        append_markup_escaped_span (out, plain_start, (gsize) (p - plain_start));
    }

    return g_string_free (out, FALSE);
}

static void
pdf_render_text_block (PdfRenderCtx *ctx,
                       const char   *text,
                       const char   *font_desc,
                       double        r,
                       double        g,
                       double        b,
                       double        indent_x,
                       double        width,
                       double        space_before,
                       double        space_after,
                       gboolean      use_markup,
                       gboolean      draw_quote_bar)
{
    PangoLayout *layout = pdf_create_layout (ctx);
    PangoFontDescription *fd = pango_font_description_from_string (font_desc);
    pango_layout_set_font_description (layout, fd);
    pango_layout_set_width (layout, (int) (width * PANGO_SCALE));
    pango_layout_set_wrap (layout, PANGO_WRAP_WORD_CHAR);
    pango_layout_set_spacing (layout, 3 * PANGO_SCALE);

    if (use_markup) {
        g_autofree char *markup = markdown_inline_to_pango (text);
        pango_layout_set_markup (layout, markup, -1);
    } else {
        const char *safe = text != NULL ? text : "";
        g_autofree char *owned = NULL;
        if (!g_utf8_validate (safe, -1, NULL)) {
            owned = g_utf8_make_valid (safe, -1);
            safe = owned;
        }
        pango_layout_set_text (layout, safe, -1);
    }

    int pw = 0, ph = 0;
    pango_layout_get_pixel_size (layout, &pw, &ph);
    double h = (double) ph;

    pdf_ensure_space (ctx, space_before + h);
    ctx->y += space_before;

    if (draw_quote_bar) {
        cairo_save (ctx->cr);
        cairo_set_source_rgb (ctx->cr, 0.01, 0.52, 0.78);
        cairo_rectangle (ctx->cr, PDF_MARGIN_X + 4.0, ctx->y, 2.5, h);
        cairo_fill (ctx->cr);
        cairo_restore (ctx->cr);
    }

    cairo_save (ctx->cr);
    cairo_set_source_rgb (ctx->cr, r, g, b);
    cairo_move_to (ctx->cr, PDF_MARGIN_X + indent_x, ctx->y);
    pango_cairo_show_layout (ctx->cr, layout);
    cairo_restore (ctx->cr);

    ctx->y += h + space_after;

    pango_font_description_free (fd);
    g_object_unref (layout);
}

static void
pdf_render_code_block (PdfRenderCtx *ctx, const char *code_text)
{
    if (code_text == NULL || code_text[0] == '\0') {
        return;
    }

    PangoLayout *layout = pdf_create_layout (ctx);
    PangoFontDescription *fd = pango_font_description_from_string ("Monospace 9");
    pango_layout_set_font_description (layout, fd);
    pango_layout_set_width (layout, (int) ((PDF_CONTENT_W - 16.0) * PANGO_SCALE));
    pango_layout_set_wrap (layout, PANGO_WRAP_WORD_CHAR);
    g_autofree char *owned_code = NULL;
    const char *safe_code = code_text;
    if (!g_utf8_validate (code_text, -1, NULL)) {
        owned_code = g_utf8_make_valid (code_text, -1);
        safe_code = owned_code;
    }
    pango_layout_set_text (layout, safe_code, -1);

    int pw = 0, ph = 0;
    pango_layout_get_pixel_size (layout, &pw, &ph);
    double box_h = (double) ph + 14.0;

    pdf_ensure_space (ctx, box_h + 8.0);

    cairo_save (ctx->cr);
    cairo_set_source_rgb (ctx->cr, 0.97, 0.98, 0.99);
    cairo_rectangle (ctx->cr, PDF_MARGIN_X, ctx->y, PDF_CONTENT_W, box_h);
    cairo_fill_preserve (ctx->cr);
    cairo_set_source_rgb (ctx->cr, 0.80, 0.84, 0.88);
    cairo_set_line_width (ctx->cr, 0.75);
    cairo_stroke (ctx->cr);

    cairo_set_source_rgb (ctx->cr, 0.12, 0.16, 0.23);
    cairo_move_to (ctx->cr, PDF_MARGIN_X + 8.0, ctx->y + 7.0);
    pango_cairo_show_layout (ctx->cr, layout);
    cairo_restore (ctx->cr);

    ctx->y += box_h + 8.0;

    pango_font_description_free (fd);
    g_object_unref (layout);
}

static void
pdf_render_rule (PdfRenderCtx *ctx)
{
    pdf_ensure_space (ctx, 12.0);
    ctx->y += 5.0;
    cairo_save (ctx->cr);
    cairo_set_source_rgb (ctx->cr, 0.82, 0.85, 0.90);
    cairo_set_line_width (ctx->cr, 0.75);
    cairo_move_to (ctx->cr, PDF_MARGIN_X, ctx->y);
    cairo_line_to (ctx->cr, PDF_PAGE_W - PDF_MARGIN_X, ctx->y);
    cairo_stroke (ctx->cr);
    cairo_restore (ctx->cr);
    ctx->y += 7.0;
}

typedef struct {
    char *key;
    char *author;
    char *title;
    char *journal;
    char *year;
    char *volume;
    char *number;
    char *pages;
    char *doi;
    int   cite_num;
} PdfBibEntry;

static void
pdf_bib_entry_free (PdfBibEntry *e)
{
    if (e == NULL) return;
    g_free (e->key);
    g_free (e->author);
    g_free (e->title);
    g_free (e->journal);
    g_free (e->year);
    g_free (e->volume);
    g_free (e->number);
    g_free (e->pages);
    g_free (e->doi);
    g_free (e);
}

static char *
pdf_clean_bib_value (const char *raw, gboolean is_author)
{
    if (raw == NULL) return g_strdup ("");
    GString *out = g_string_new ("");
    for (const char *p = raw; *p != '\0'; p++) {
        if (*p == '{' || *p == '}') continue;
        if (*p == '\n' || *p == '\r' || *p == '\t') {
            if (out->len > 0 && out->str[out->len - 1] != ' ')
                g_string_append_c (out, ' ');
            continue;
        }
        if (*p == ' ' && out->len > 0 && out->str[out->len - 1] == ' ') continue;
        g_string_append_c (out, *p);
    }
    char *s = g_string_free (out, FALSE);
    g_strstrip (s);
    GString *clean = g_string_new ("");
    for (const char *q = s; *q != '\0'; ) {
        if (q[0] == '-' && q[1] == '-') {
            g_string_append (clean, "\xe2\x80\x93");
            q += 2;
        } else if (g_str_has_prefix (q, "$\\beta$")) {
            g_string_append (clean, "\xce\xb2");
            q += 7;
        } else if (g_str_has_prefix (q, "$\\alpha$")) {
            g_string_append (clean, "\xce\xb1");
            q += 8;
        } else if (is_author && g_str_has_prefix (q, " and others")) {
            g_string_append (clean, " et al.");
            q += 11;
        } else if (is_author && g_str_has_prefix (q, " and ")) {
            g_string_append (clean, ", ");
            q += 5;
        } else {
            g_string_append_c (clean, *q++);
        }
    }
    g_free (s);
    return g_string_free (clean, FALSE);
}

static GPtrArray *
pdf_load_bib_entries (const char *bib_path)
{
    GPtrArray *list = g_ptr_array_new_with_free_func ((GDestroyNotify) pdf_bib_entry_free);
    if (bib_path == NULL || !g_file_test (bib_path, G_FILE_TEST_EXISTS)) {
        return list;
    }
    g_autofree char *content = NULL;
    if (!g_file_get_contents (bib_path, &content, NULL, NULL) || content == NULL) {
        return list;
    }

    const char *p = content;
    while ((p = strchr (p, '@')) != NULL) {
        p++;
        while (g_ascii_isalpha (*p)) p++;
        while (*p == ' ' || *p == '\t') p++;
        if (*p != '{') continue;
        p++;
        const char *key_start = p;
        while (*p != '\0' && *p != ',' && *p != '}' && !g_ascii_isspace (*p)) p++;
        if (p == key_start) continue;
        char *key = g_strndup (key_start, (gsize) (p - key_start));
        while (*p != '\0' && *p != ',' && *p != '}') p++;
        if (*p == ',') p++;

        /* Locate matching closing brace for this entry */
        int depth = 1;
        const char *entry_start = p;
        while (*p != '\0' && depth > 0) {
            if (*p == '{') depth++;
            else if (*p == '}') depth--;
            if (depth > 0) p++;
        }
        g_autofree char *body = g_strndup (entry_start, (gsize) (p - entry_start));
        if (*p == '}') p++;

        PdfBibEntry *e = g_new0 (PdfBibEntry, 1);
        e->key = key;

        /* Parse field = {value} or field = "value" pairs */
        const char *f = body;
        while (*f != '\0') {
            while (*f != '\0' && (g_ascii_isspace (*f) || *f == ',')) f++;
            if (*f == '\0') break;
            const char *name_s = f;
            while (g_ascii_isalnum (*f) || *f == '_' || *f == '-') f++;
            if (f == name_s) { f++; continue; }
            g_autofree char *fname = g_ascii_strdown (name_s, (gssize) (f - name_s));
            while (*f == ' ' || *f == '\t') f++;
            if (*f != '=') { while (*f != '\0' && *f != ',') f++; continue; }
            f++;
            while (*f == ' ' || *f == '\t') f++;

            g_autofree char *val = NULL;
            if (*f == '{') {
                f++;
                int fd = 1;
                const char *vs = f;
                while (*f != '\0' && fd > 0) {
                    if (*f == '{') fd++;
                    else if (*f == '}') fd--;
                    if (fd > 0) f++;
                }
                val = g_strndup (vs, (gsize) (f - vs));
                if (*f == '}') f++;
            } else if (*f == '"') {
                f++;
                const char *vs = f;
                while (*f != '\0' && *f != '"') f++;
                val = g_strndup (vs, (gsize) (f - vs));
                if (*f == '"') f++;
            } else {
                const char *vs = f;
                while (*f != '\0' && *f != ',' && *f != '\n' && *f != '\r') f++;
                val = g_strndup (vs, (gsize) (f - vs));
            }

            if (g_strcmp0 (fname, "author") == 0) { g_free (e->author); e->author = pdf_clean_bib_value (val, TRUE); }
            else if (g_strcmp0 (fname, "title") == 0) { g_free (e->title); e->title = pdf_clean_bib_value (val, FALSE); }
            else if (g_strcmp0 (fname, "journal") == 0) { g_free (e->journal); e->journal = pdf_clean_bib_value (val, FALSE); }
            else if (g_strcmp0 (fname, "year") == 0) { g_free (e->year); e->year = pdf_clean_bib_value (val, FALSE); }
            else if (g_strcmp0 (fname, "volume") == 0) { g_free (e->volume); e->volume = pdf_clean_bib_value (val, FALSE); }
            else if (g_strcmp0 (fname, "number") == 0) { g_free (e->number); e->number = pdf_clean_bib_value (val, FALSE); }
            else if (g_strcmp0 (fname, "pages") == 0) { g_free (e->pages); e->pages = pdf_clean_bib_value (val, FALSE); }
            else if (g_strcmp0 (fname, "doi") == 0) { g_free (e->doi); e->doi = pdf_clean_bib_value (val, FALSE); }
        }
        g_ptr_array_add (list, e);
    }
    return list;
}

static char *
pdf_latex_math_to_unicode (const char *expr)
{
    if (expr == NULL) return g_strdup ("");
    static const struct { const char *cmd; const char *uni; } map[] = {
        { "\\mathrm{", "" },
        { "\\text{--}", "\xe2\x80\x93" },
        { "\\text{", "" },
        { "\\alpha", "\xce\xb1" },
        { "\\beta", "\xce\xb2" },
        { "\\gamma", "\xce\xb3" },
        { "\\delta", "\xce\xb4" },
        { "\\Delta", "\xce\x94" },
        { "\\approx", "\xe2\x89\x88" },
        { "\\to", "\xe2\x86\x92" },
        { "\\cdot", "\xc2\xb7" },
        { "\\times", "\xc3\x97" },
        { "\\leq", "\xe2\x89\xa4" },
        { "\\geq", "\xe2\x89\xa5" },
        { "\\neq", "\xe2\x89\xa0" },
        { "\\pm", "\xc2\xb1" },
        { "\\infty", "\xe2\x88\x9e" },
        { "\\,", " " },
        { "\\;", " " },
        { NULL, NULL }
    };

    GString *out = g_string_new ("");
    const char *p = expr;
    while (*p != '\0') {
        /* Handle \frac{num}{den} -> (num) / (den) */
        if (g_str_has_prefix (p, "\\frac{")) {
            p += 6;
            int d = 1;
            const char *ns = p;
            while (*p != '\0' && d > 0) { if (*p == '{') d++; else if (*p == '}') d--; if (d > 0) p++; }
            g_autofree char *num_raw = g_strndup (ns, (gsize) (p - ns));
            if (*p == '}') p++;
            if (*p == '{') {
                p++;
                d = 1;
                const char *ds = p;
                while (*p != '\0' && d > 0) { if (*p == '{') d++; else if (*p == '}') d--; if (d > 0) p++; }
                g_autofree char *den_raw = g_strndup (ds, (gsize) (p - ds));
                if (*p == '}') p++;
                g_autofree char *num = pdf_latex_math_to_unicode (num_raw);
                g_autofree char *den = pdf_latex_math_to_unicode (den_raw);
                g_string_append_printf (out, "(%s) / (%s)", num, den);
                continue;
            }
        }

        gboolean matched = FALSE;
        for (int i = 0; map[i].cmd != NULL; i++) {
            size_t clen = strlen (map[i].cmd);
            if (strncmp (p, map[i].cmd, clen) == 0) {
                g_string_append (out, map[i].uni);
                p += clen;
                matched = TRUE;
                break;
            }
        }
        if (matched) continue;

        /* Subscripts: _2 -> ₂, _{50} -> ₅₀, _{\mathrm{HR}} -> _HR */
        if (*p == '_') {
            p++;
            gboolean braced = (*p == '{');
            if (braced) {
                p++;
                int sd = 1;
                const char *ss = p;
                while (*p != '\0' && sd > 0) {
                    if (*p == '{') sd++;
                    else if (*p == '}') sd--;
                    if (sd > 0) p++;
                }
                g_autofree char *sub_raw = g_strndup (ss, (gsize) (p - ss));
                if (*p == '}') p++;
                g_autofree char *sub_u = pdf_latex_math_to_unicode (sub_raw);
                if (g_strcmp0 (sub_u, "0") == 0) g_string_append (out, "\xe2\x82\x80");
                else if (g_strcmp0 (sub_u, "1") == 0) g_string_append (out, "\xe2\x82\x81");
                else if (g_strcmp0 (sub_u, "2") == 0) g_string_append (out, "\xe2\x82\x82");
                else if (g_strcmp0 (sub_u, "50") == 0) g_string_append (out, "\xe2\x82\x85\xe2\x82\x80");
                else if (g_strcmp0 (sub_u, "O2") == 0 || g_strcmp0 (sub_u, "O\xe2\x82\x82") == 0) g_string_append (out, "O\xe2\x82\x82");
                else g_string_append_printf (out, "_%s", sub_u);
            } else {
                if (*p == '0') g_string_append (out, "\xe2\x82\x80");
                else if (*p == '1') g_string_append (out, "\xe2\x82\x81");
                else if (*p == '2') g_string_append (out, "\xe2\x82\x82");
                else if (*p == '3') g_string_append (out, "\xe2\x82\x83");
                else if (*p == '4') g_string_append (out, "\xe2\x82\x84");
                else if (*p == 'H') g_string_append (out, "\xe2\x82\x95");
                else g_string_append_c (out, *p);
                if (*p != '\0') p++;
            }
            continue;
        }

        /* Superscripts: ^{2+} -> ²⁺, ^+ -> ⁺ */
        if (*p == '^') {
            p++;
            gboolean braced = (*p == '{');
            if (braced) p++;
            while (*p != '\0' && (braced ? (*p != '}') : (g_ascii_isalnum (*p) || *p == '+' || *p == '-'))) {
                if (*p == '0') g_string_append (out, "\xe2\x81\xb0");
                else if (*p == '1') g_string_append (out, "\xc2\xb9");
                else if (*p == '2') g_string_append (out, "\xc2\xb2");
                else if (*p == '3') g_string_append (out, "\xc2\xb3");
                else if (*p == '+') g_string_append (out, "\xe2\x81\xba");
                else if (*p == '-') g_string_append (out, "\xe2\x81\xbb");
                else if (*p == '\\' || *p == ' ' || *p == ',') {}
                else g_string_append_c (out, *p);
                p++;
                if (!braced) break;
            }
            if (braced && *p == '}') p++;
            continue;
        }

        if (*p == '{' || *p == '}') { p++; continue; }
        g_string_append_c (out, *p++);
    }
    return g_string_free (out, FALSE);
}

static char *
pdf_preprocess_inline (const char *line, GPtrArray *bib_entries, int *next_cite_num)
{
    GString *out = g_string_new ("");
    const char *p = line != NULL ? line : "";
    while (*p != '\0') {
        /* Resolve [@key] or [@key1; @key2] citations */
        if (p[0] == '[' && p[1] == '@' && bib_entries != NULL && bib_entries->len > 0) {
            const char *end = strchr (p + 1, ']');
            if (end != NULL) {
                g_autofree char *inner = g_strndup (p + 1, (gsize) (end - (p + 1)));
                g_auto (GStrv) parts = g_strsplit (inner, ";", -1);
                GString *nums = g_string_new ("");
                gboolean any_resolved = FALSE;
                for (int i = 0; parts[i] != NULL; i++) {
                    g_autofree char *tok = g_strdup (parts[i]);
                    g_strstrip (tok);
                    if (tok[0] == '@') {
                        const char *k = tok + 1;
                        for (guint j = 0; j < bib_entries->len; j++) {
                            PdfBibEntry *be = g_ptr_array_index (bib_entries, j);
                            if (g_strcmp0 (be->key, k) == 0) {
                                if (be->cite_num == 0) {
                                    be->cite_num = (*next_cite_num)++;
                                }
                                if (nums->len > 0) g_string_append (nums, ", ");
                                g_string_append_printf (nums, "%d", be->cite_num);
                                any_resolved = TRUE;
                                break;
                            }
                        }
                    }
                }
                if (any_resolved) {
                    g_string_append_printf (out, "[%s]", nums->str);
                    g_string_free (nums, TRUE);
                    p = end + 1;
                    continue;
                }
                g_string_free (nums, TRUE);
            }
        }
        /* Convert inline $...$ LaTeX math to Unicode */
        if (p[0] == '$' && p[1] != '$') {
            const char *end = strchr (p + 1, '$');
            if (end != NULL && end > p + 1) {
                g_autofree char *raw_math = g_strndup (p + 1, (gsize) (end - (p + 1)));
                g_autofree char *uni = pdf_latex_math_to_unicode (raw_math);
                g_string_append (out, uni);
                p = end + 1;
                continue;
            }
        }
        g_string_append_c (out, *p++);
    }
    return g_string_free (out, FALSE);
}

static void
pdf_render_display_math (PdfRenderCtx *ctx, const char *raw_math)
{
    g_autofree char *uni = pdf_latex_math_to_unicode (raw_math);
    g_strstrip (uni);
    if (uni[0] == '\0') return;
    g_autofree char *safe_uni = g_utf8_make_valid (uni, -1);

    PangoLayout *layout = pdf_create_layout (ctx);
    PangoFontDescription *fd = pango_font_description_from_string ("Serif Italic 11.5");
    pango_layout_set_font_description (layout, fd);
    pango_layout_set_alignment (layout, PANGO_ALIGN_CENTER);
    pango_layout_set_width (layout, (int) ((PDF_CONTENT_W - 24.0) * PANGO_SCALE));
    pango_layout_set_text (layout, safe_uni, -1);

    int pw = 0, ph = 0;
    pango_layout_get_pixel_size (layout, &pw, &ph);
    double box_h = (double) ph + 16.0;
    pdf_ensure_space (ctx, box_h + 10.0);

    cairo_save (ctx->cr);
    cairo_set_source_rgb (ctx->cr, 0.96, 0.97, 0.99);
    cairo_rectangle (ctx->cr, PDF_MARGIN_X, ctx->y, PDF_CONTENT_W, box_h);
    cairo_fill_preserve (ctx->cr);
    cairo_set_source_rgb (ctx->cr, 0.82, 0.86, 0.92);
    cairo_set_line_width (ctx->cr, 0.6);
    cairo_stroke (ctx->cr);
    cairo_set_source_rgb (ctx->cr, 0.08, 0.12, 0.22);
    cairo_move_to (ctx->cr, PDF_MARGIN_X + 12.0, ctx->y + 8.0);
    pango_cairo_show_layout (ctx->cr, layout);
    cairo_restore (ctx->cr);

    ctx->y += box_h + 10.0;
    pango_font_description_free (fd);
    g_object_unref (layout);
}

static void
pdf_render_table (PdfRenderCtx *ctx, GPtrArray *raw_rows, GPtrArray *bib_entries, int *next_cite_num)
{
    if (raw_rows == NULL || raw_rows->len == 0) return;

    GPtrArray *parsed = g_ptr_array_new_with_free_func ((GDestroyNotify) g_strfreev);
    int ncols = 0;
    for (guint i = 0; i < raw_rows->len; i++) {
        const char *line = g_ptr_array_index (raw_rows, i);
        g_autofree char *t = g_strdup (line);
        g_strstrip (t);
        const char *ts = t;
        if (ts[0] == '|') ts++;
        g_autofree char *inner = g_strdup (ts);
        size_t len = strlen (inner);
        if (len > 0 && inner[len - 1] == '|') inner[len - 1] = '\0';
        g_auto (GStrv) cells = g_strsplit (inner, "|", -1);
        gboolean is_sep = TRUE;
        int cnt = 0;
        for (int c = 0; cells[c] != NULL; c++) {
            g_strstrip (cells[c]);
            cnt++;
            for (const char *s = cells[c]; *s != '\0'; s++) {
                if (*s != '-' && *s != ':' && *s != ' ') is_sep = FALSE;
            }
        }
        if (is_sep && cnt > 0) continue;
        if (cnt > ncols) ncols = cnt;
        g_ptr_array_add (parsed, g_strdupv (cells));
    }
    if (ncols == 0 || parsed->len == 0) {
        g_ptr_array_unref (parsed);
        return;
    }

    double col_w = PDF_CONTENT_W / (double) ncols;
    for (guint r = 0; r < parsed->len; r++) {
        char **cells = g_ptr_array_index (parsed, r);
        gboolean is_hdr = (r == 0);
        double row_h = 0.0;
        PangoLayout **layouts = g_new0 (PangoLayout *, ncols);
        PangoFontDescription *fd = pango_font_description_from_string (is_hdr ? "Sans Bold 9" : "Sans 8.8");

        for (int c = 0; c < ncols; c++) {
            const char *raw_cell = (cells[c] != NULL) ? cells[c] : "";
            g_autofree char *pre = pdf_preprocess_inline (raw_cell, bib_entries, next_cite_num);
            g_autofree char *mk = markdown_inline_to_pango (pre);
            PangoLayout *ly = pdf_create_layout (ctx);
            pango_layout_set_font_description (ly, fd);
            pango_layout_set_width (ly, (int) ((col_w - 10.0) * PANGO_SCALE));
            pango_layout_set_wrap (ly, PANGO_WRAP_WORD_CHAR);
            pango_layout_set_markup (ly, mk, -1);
            int pw = 0, ph = 0;
            pango_layout_get_pixel_size (ly, &pw, &ph);
            if ((double) ph + 10.0 > row_h) row_h = (double) ph + 10.0;
            layouts[c] = ly;
        }
        pdf_ensure_space (ctx, row_h + 2.0);
        cairo_save (ctx->cr);
        if (is_hdr) {
            cairo_set_source_rgb (ctx->cr, 0.90, 0.93, 0.97);
        } else if (r % 2 == 0) {
            cairo_set_source_rgb (ctx->cr, 0.98, 0.985, 0.995);
        } else {
            cairo_set_source_rgb (ctx->cr, 1.0, 1.0, 1.0);
        }
        cairo_rectangle (ctx->cr, PDF_MARGIN_X, ctx->y, PDF_CONTENT_W, row_h);
        cairo_fill_preserve (ctx->cr);
        cairo_set_source_rgb (ctx->cr, 0.78, 0.82, 0.88);
        cairo_set_line_width (ctx->cr, 0.5);
        cairo_stroke (ctx->cr);

        cairo_set_source_rgb (ctx->cr, 0.08, 0.12, 0.20);
        for (int c = 0; c < ncols; c++) {
            double x = PDF_MARGIN_X + c * col_w;
            cairo_move_to (ctx->cr, x + 5.0, ctx->y + 5.0);
            pango_cairo_show_layout (ctx->cr, layouts[c]);
            g_object_unref (layouts[c]);
        }
        cairo_restore (ctx->cr);
        pango_font_description_free (fd);
        g_free (layouts);
        ctx->y += row_h;
    }
    ctx->y += 8.0;
    g_ptr_array_unref (parsed);
}

static void
pdf_render_mermaid_flow (PdfRenderCtx *ctx, const char *code_text)
{
    GPtrArray *labels = g_ptr_array_new_with_free_func (g_free);
    g_auto (GStrv) lines = g_strsplit (code_text != NULL ? code_text : "", "\n", -1);
    for (int i = 0; lines[i] != NULL; i++) {
        const char *q = strchr (lines[i], '"');
        while (q != NULL) {
            const char *q2 = strchr (q + 1, '"');
            if (q2 == NULL) break;
            char *lbl = g_strndup (q + 1, (gsize) (q2 - (q + 1)));
            gboolean dup = FALSE;
            for (guint j = 0; j < labels->len; j++) {
                if (g_strcmp0 (g_ptr_array_index (labels, j), lbl) == 0) { dup = TRUE; break; }
            }
            if (!dup) g_ptr_array_add (labels, lbl);
            else g_free (lbl);
            q = strchr (q2 + 1, '"');
        }
    }
    if (labels->len == 0) {
        g_ptr_array_unref (labels);
        pdf_render_code_block (ctx, code_text);
        return;
    }

    GString *flow = g_string_new ("");
    for (guint i = 0; i < labels->len; i++) {
        if (i > 0) g_string_append (flow, "  \xe2\x86\x92  ");
        g_string_append_printf (flow, "[ %s ]", (const char *) g_ptr_array_index (labels, i));
    }

    PangoLayout *ly = pdf_create_layout (ctx);
    PangoFontDescription *fd = pango_font_description_from_string ("Sans Bold 8.8");
    pango_layout_set_font_description (ly, fd);
    pango_layout_set_width (ly, (int) ((PDF_CONTENT_W - 24.0) * PANGO_SCALE));
    pango_layout_set_alignment (ly, PANGO_ALIGN_CENTER);
    pango_layout_set_wrap (ly, PANGO_WRAP_WORD_CHAR);
    pango_layout_set_text (ly, flow->str, -1);

    int pw = 0, ph = 0;
    pango_layout_get_pixel_size (ly, &pw, &ph);
    double box_h = (double) ph + 20.0;
    pdf_ensure_space (ctx, box_h + 10.0);

    cairo_save (ctx->cr);
    cairo_set_source_rgb (ctx->cr, 0.94, 0.96, 0.99);
    cairo_rectangle (ctx->cr, PDF_MARGIN_X, ctx->y, PDF_CONTENT_W, box_h);
    cairo_fill_preserve (ctx->cr);
    cairo_set_source_rgb (ctx->cr, 0.36, 0.55, 0.78);
    cairo_set_line_width (ctx->cr, 0.85);
    cairo_stroke (ctx->cr);
    cairo_set_source_rgb (ctx->cr, 0.12, 0.22, 0.38);
    cairo_move_to (ctx->cr, PDF_MARGIN_X + 12.0, ctx->y + 10.0);
    pango_cairo_show_layout (ctx->cr, ly);
    cairo_restore (ctx->cr);

    ctx->y += box_h + 10.0;
    pango_font_description_free (fd);
    g_object_unref (ly);
    g_string_free (flow, TRUE);
    g_ptr_array_unref (labels);
}

static gint
pdf_compare_bib_by_num (gconstpointer a, gconstpointer b)
{
    const PdfBibEntry *ea = *(const PdfBibEntry **) a;
    const PdfBibEntry *eb = *(const PdfBibEntry **) b;
    return ea->cite_num - eb->cite_num;
}

gboolean
imladris_export_render_pdf (const char  *output_path,
                            const char  *title,
                            const char  *author,
                            const char  *date,
                            const char  *markdown_body,
                            GError     **error)
{
    if (output_path == NULL || output_path[0] == '\0') {
        g_set_error (error, G_IO_ERROR, G_IO_ERROR_INVALID_ARGUMENT,
                     "Invalid NULL or empty output_path passed to PDF renderer");
        return FALSE;
    }

    cairo_surface_t *surface = cairo_pdf_surface_create (output_path, PDF_PAGE_W, PDF_PAGE_H);
    cairo_status_t st = cairo_surface_status (surface);
    if (st != CAIRO_STATUS_SUCCESS) {
        cairo_surface_destroy (surface);
        g_set_error (error, G_IO_ERROR, G_IO_ERROR_FAILED,
                     "Failed to create PDF surface: %s", cairo_status_to_string (st));
        return FALSE;
    }

    cairo_t *cr = cairo_create (surface);
    /* Use a dedicated per-call PangoFontMap/PangoContext for thread safety off the GTK main thread */
    PangoFontMap *fontmap = pango_cairo_font_map_new ();
    PangoContext *pango_ctx = pango_font_map_create_context (fontmap);
    PdfRenderCtx ctx = {
        .surface = surface,
        .cr = cr,
        .pango_ctx = pango_ctx,
        .y = PDF_MARGIN_TOP,
        .page_num = 1
    };

    if (title != NULL && title[0] != '\0') {
        pdf_render_text_block (&ctx, title, "Sans Bold 20", 0.06, 0.09, 0.16,
                               0.0, PDF_CONTENT_W, 0.0, 4.0, FALSE, FALSE);
    }

    if ((author != NULL && author[0] != '\0') || (date != NULL && date[0] != '\0')) {
        g_autofree char *sub = NULL;
        if (author != NULL && author[0] != '\0' && date != NULL && date[0] != '\0') {
            sub = g_strdup_printf ("%s  •  %s", author, date);
        } else if (author != NULL && author[0] != '\0') {
            sub = g_strdup (author);
        } else {
            sub = g_strdup (date);
        }
        pdf_render_text_block (&ctx, sub, "Sans Italic 10", 0.39, 0.45, 0.55,
                               0.0, PDF_CONTENT_W, 0.0, 8.0, FALSE, FALSE);
    }

    if (title != NULL && title[0] != '\0') {
        pdf_render_rule (&ctx);
    }

    g_auto (GStrv) lines = g_strsplit (markdown_body != NULL ? markdown_body : "", "\n", -1);
    gboolean in_code = FALSE;
    char code_fence_char = '\0';
    gboolean in_mermaid = FALSE;
    gboolean in_math = FALSE;
    GString *code_buf = g_string_new ("");
    GString *math_buf = g_string_new ("");
    GPtrArray *table_rows = g_ptr_array_new_with_free_func (g_free);
    int start_line = 0;
    g_autofree char *bib_rel = NULL;

    /* Skip leading UTF-8 BOM + YAML frontmatter block if caller passed raw .qmd/.Rmd */
    if (lines[0] != NULL) {
        g_autofree char *first = g_strdup (lines[0]);
        if ((unsigned char) first[0] == 0xEF &&
            (unsigned char) first[1] == 0xBB &&
            (unsigned char) first[2] == 0xBF) {
            memmove (first, first + 3, strlen (first + 3) + 1);
        }
        g_strstrip (first);
        if (g_strcmp0 (first, "---") == 0) {
            for (int k = 1; lines[k] != NULL; k++) {
                g_autofree char *cand = g_strdup (lines[k]);
                g_strstrip (cand);
                if (g_str_has_prefix (cand, "bibliography:")) {
                    g_free (bib_rel);
                    bib_rel = g_strdup (cand + 13);
                    g_strstrip (bib_rel);
                    size_t blen = strlen (bib_rel);
                    if (blen >= 2 &&
                        ((bib_rel[0] == '"' && bib_rel[blen - 1] == '"') ||
                         (bib_rel[0] == '\'' && bib_rel[blen - 1] == '\''))) {
                        bib_rel[blen - 1] = '\0';
                        memmove (bib_rel, bib_rel + 1, blen - 1);
                        g_strstrip (bib_rel);
                    }
                }
                if (g_strcmp0 (cand, "---") == 0) {
                    start_line = k + 1;
                    break;
                }
            }
        }
    }

    g_autofree char *out_dir = g_path_get_dirname (output_path);
    g_autofree char *bib_path = NULL;
    if (bib_rel != NULL && bib_rel[0] != '\0') {
        bib_path = g_path_is_absolute (bib_rel)
            ? g_strdup (bib_rel)
            : g_build_filename (out_dir, bib_rel, NULL);
    }
    GPtrArray *bib_entries = pdf_load_bib_entries (bib_path);
    int next_cite_num = 1;
    gboolean saw_references_heading = FALSE;

    for (int i = start_line; lines[i] != NULL; i++) {
        g_autofree char *trimmed = g_strdup (lines[i]);
        g_strstrip (trimmed);

        gboolean is_fence = g_str_has_prefix (trimmed, "```") || g_str_has_prefix (trimmed, "~~~");
        if (is_fence && (!in_code || trimmed[0] == code_fence_char)) {
            if (table_rows->len > 0) {
                pdf_render_table (&ctx, table_rows, bib_entries, &next_cite_num);
                g_ptr_array_set_size (table_rows, 0);
            }
            if (in_code) {
                if (in_mermaid) {
                    pdf_render_mermaid_flow (&ctx, code_buf->str);
                } else {
                    pdf_render_code_block (&ctx, code_buf->str);
                }
                g_string_truncate (code_buf, 0);
                in_code = FALSE;
                code_fence_char = '\0';
                in_mermaid = FALSE;
            } else {
                in_code = TRUE;
                code_fence_char = trimmed[0];
                in_mermaid = g_str_has_prefix (trimmed + 3, "mermaid");
            }
            continue;
        }

        if (in_code) {
            if (code_buf->len > 0) {
                g_string_append_c (code_buf, '\n');
            }
            g_string_append (code_buf, lines[i]);
            continue;
        }

        if (g_strcmp0 (trimmed, "$$") == 0) {
            if (table_rows->len > 0) {
                pdf_render_table (&ctx, table_rows, bib_entries, &next_cite_num);
                g_ptr_array_set_size (table_rows, 0);
            }
            if (in_math) {
                pdf_render_display_math (&ctx, math_buf->str);
                g_string_truncate (math_buf, 0);
                in_math = FALSE;
            } else {
                in_math = TRUE;
            }
            continue;
        }

        if (in_math) {
            if (math_buf->len > 0) g_string_append_c (math_buf, ' ');
            g_string_append (math_buf, trimmed);
            continue;
        }

        if (trimmed[0] == '|') {
            g_ptr_array_add (table_rows, g_strdup (trimmed));
            continue;
        }
        if (table_rows->len > 0) {
            pdf_render_table (&ctx, table_rows, bib_entries, &next_cite_num);
            g_ptr_array_set_size (table_rows, 0);
        }

        if (trimmed[0] == '\0') {
            ctx.y += 4.0;
            continue;
        }

        g_autofree char *proc = pdf_preprocess_inline (trimmed, bib_entries, &next_cite_num);

        if (g_strcmp0 (proc, "---") == 0 || g_strcmp0 (proc, "***") == 0) {
            pdf_render_rule (&ctx);
        } else if (g_str_has_prefix (proc, "#### ")) {
            pdf_render_text_block (&ctx, proc + 5, "Sans Bold 11.5", 0.06, 0.09, 0.16,
                                   0.0, PDF_CONTENT_W, 8.0, 4.0, TRUE, FALSE);
        } else if (g_str_has_prefix (proc, "### ")) {
            if (g_ascii_strcasecmp (proc + 4, "References") == 0) {
                saw_references_heading = TRUE;
            }
            pdf_render_text_block (&ctx, proc + 4, "Sans Bold 13", 0.06, 0.09, 0.16,
                                   0.0, PDF_CONTENT_W, 10.0, 4.0, TRUE, FALSE);
        } else if (g_str_has_prefix (proc, "## ")) {
            if (g_ascii_strcasecmp (proc + 3, "References") == 0) {
                saw_references_heading = TRUE;
            }
            pdf_render_text_block (&ctx, proc + 3, "Sans Bold 15", 0.06, 0.09, 0.16,
                                   0.0, PDF_CONTENT_W, 12.0, 5.0, TRUE, FALSE);
        } else if (g_str_has_prefix (proc, "# ")) {
            if (g_ascii_strcasecmp (proc + 2, "References") == 0) {
                saw_references_heading = TRUE;
            }
            pdf_render_text_block (&ctx, proc + 2, "Sans Bold 18", 0.06, 0.09, 0.16,
                                   0.0, PDF_CONTENT_W, 14.0, 6.0, TRUE, FALSE);
        } else if (g_str_has_prefix (proc, "> ")) {
            pdf_render_text_block (&ctx, proc + 2, "Sans Italic 10.5", 0.32, 0.38, 0.48,
                                   14.0, PDF_CONTENT_W - 14.0, 4.0, 6.0, TRUE, TRUE);
        } else if (g_str_has_prefix (proc, "- ") || g_str_has_prefix (proc, "* ")) {
            g_autofree char *bullet_line = g_strdup_printf ("\xe2\x80\xa2  %s", proc + 2);
            pdf_render_text_block (&ctx, bullet_line, "Sans 10.5", 0.12, 0.16, 0.23,
                                   12.0, PDF_CONTENT_W - 12.0, 1.0, 4.0, TRUE, FALSE);
        } else {
            const char *np = proc;
            while (g_ascii_isdigit (*np)) np++;
            if (np > proc && np[0] == '.' && np[1] == ' ') {
                pdf_render_text_block (&ctx, proc, "Sans 10.5", 0.12, 0.16, 0.23,
                                       12.0, PDF_CONTENT_W - 12.0, 1.0, 4.0, TRUE, FALSE);
            } else {
                pdf_render_text_block (&ctx, proc, "Sans 10.5", 0.12, 0.16, 0.23,
                                       0.0, PDF_CONTENT_W, 1.0, 6.0, TRUE, FALSE);
            }
        }
    }

    if (table_rows->len > 0) {
        pdf_render_table (&ctx, table_rows, bib_entries, &next_cite_num);
    }
    if (in_math && math_buf->len > 0) {
        pdf_render_display_math (&ctx, math_buf->str);
    }
    if (in_code && code_buf->len > 0) {
        if (in_mermaid) pdf_render_mermaid_flow (&ctx, code_buf->str);
        else pdf_render_code_block (&ctx, code_buf->str);
    }

    /* Emit formatted numbered references if any citations were resolved */
    if (bib_entries != NULL && next_cite_num > 1) {
        GPtrArray *cited = g_ptr_array_new ();
        for (guint j = 0; j < bib_entries->len; j++) {
            PdfBibEntry *be = g_ptr_array_index (bib_entries, j);
            if (be->cite_num > 0) g_ptr_array_add (cited, be);
        }
        g_ptr_array_sort (cited, pdf_compare_bib_by_num);
        if (!saw_references_heading && cited->len > 0) {
            pdf_render_text_block (&ctx, "References", "Sans Bold 18", 0.06, 0.09, 0.16,
                                   0.0, PDF_CONTENT_W, 14.0, 6.0, TRUE, FALSE);
        }
        for (guint j = 0; j < cited->len; j++) {
            PdfBibEntry *be = g_ptr_array_index (cited, j);
            GString *ref = g_string_new ("");
            g_string_append_printf (ref, "[%d] ", be->cite_num);
            if (be->author && be->author[0]) g_string_append_printf (ref, "%s. ", be->author);
            if (be->title && be->title[0]) g_string_append_printf (ref, "%s. ", be->title);
            if (be->journal && be->journal[0]) g_string_append_printf (ref, "*%s*", be->journal);
            if (be->year && be->year[0]) g_string_append_printf (ref, " (%s)", be->year);
            if (be->volume && be->volume[0]) g_string_append_printf (ref, ", %s", be->volume);
            if (be->number && be->number[0]) g_string_append_printf (ref, "(%s)", be->number);
            if (be->pages && be->pages[0]) g_string_append_printf (ref, ", %s", be->pages);
            if (be->doi && be->doi[0]) g_string_append_printf (ref, ". https://doi.org/%s", be->doi);
            g_string_append_c (ref, '.');
            pdf_render_text_block (&ctx, ref->str, "Sans 9.5", 0.15, 0.18, 0.25,
                                   14.0, PDF_CONTENT_W - 14.0, 1.0, 4.0, TRUE, FALSE);
            g_string_free (ref, TRUE);
        }
        g_ptr_array_unref (cited);
    }

    g_ptr_array_unref (bib_entries);
    g_ptr_array_unref (table_rows);
    g_string_free (math_buf, TRUE);
    g_string_free (code_buf, TRUE);

    pdf_draw_page_footer (&ctx);
    cairo_show_page (cr);
    cairo_surface_finish (surface);
    st = cairo_surface_status (surface);

    g_object_unref (pango_ctx);
    g_object_unref (fontmap);
    cairo_destroy (cr);
    cairo_surface_destroy (surface);

    if (st != CAIRO_STATUS_SUCCESS) {
        g_set_error (error, G_IO_ERROR, G_IO_ERROR_FAILED,
                     "PDF surface finish failed: %s", cairo_status_to_string (st));
        return FALSE;
    }

    return TRUE;
}
