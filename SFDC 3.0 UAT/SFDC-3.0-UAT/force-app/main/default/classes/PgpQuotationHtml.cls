/**
 * Price Quotation HTML (moved from the pgpPriceQuotation LWC to Apex, 19-Oct-2026), so the
 * same document is used by the "Create Price Quotation" action and attached to the approval
 * email. Output is identical to the former client-side builder.
 *
 * IMPORTANT - Blob.toPdf() / renderAs="pdf" render only an old, narrow subset of HTML/CSS.
 * Everything below is built with tables + inline styles and literal hex colours on purpose.
 * Do NOT introduce flexbox, CSS grid, custom properties, @page, @media, box-shadow,
 * border-radius, web fonts or remote images other than the logo resource.
 */
public with sharing class PgpQuotationHtml {

    // Palette by role (06-Oct-2026)
    private static final String C_INK = '#1f2a37';
    private static final String C_TITLE = '#0b3a6e';
    private static final String C_BAR = '#2c5282';
    private static final String C_BRAND = '#0176d3';
    private static final String C_BANNER = '#eaf2fc';
    private static final String C_BAND = '#dde9f8';
    private static final String C_SOFT = '#f1f6fd';
    private static final String C_HEAD = '#eef3f9';
    private static final String C_LABEL_BG = '#f7f9fc';
    private static final String C_MUTED = '#5b6b7d';
    private static final String C_LINE = '#d3dce8';
    private static final String C_STRONG = '#9db5d3';
    private static final String C_WHITE = '#ffffff';

    private static final List<String> COMPANY_ADDRESS = new List<String>{
        'PGP Glass Private Limited,', '1102 11th Floor,', 'Tower 2B,', 'One World Center,',
        'Senapati Bapat Marg,', 'Prabhadevi (West),', 'Mumbai - 400013,', 'Maharashtra (India)'
    };

    /** Full HTML document (screen preview and PDF share it). */
    public static String document(PgpPriceQuotationController.Quotation q) {
        return '<!DOCTYPE html><html><headHtml><meta charset="UTF-8"/><title>Price Quotation</title></headHtml>' +
               '<body style="font-family:Helvetica,Arial,sans-serif;color:' + C_INK + ';font-size:11px">' +
               body(q) + '</body></html>';
    }

    /** Document body; the US/Canada region uses the US layout, else the India layout. */
    public static String body(PgpPriceQuotationController.Quotation q) {
        if (q.region == 'US' || q.region == 'Canada') {
            return usBody(q);
        }
        return letterhead(q) + title(q) + headerGrid(q) +
               (q.isMoq == true ? moqBlocks(q) : lineBlocks(q)) +
               summary(q) + totals(q) + signatures(q) + footer(q);
    }

    // ------------------------------------------------------------------ helpers

    private static String esc(Object value) {
        return value == null ? '' : String.valueOf(value).escapeHtml4();
    }
    private static String cellStyle(String extra) {
        return 'border:1px solid ' + C_LINE + ';padding:5px 8px;vertical-align:top;' + (extra == null ? '' : extra);
    }
    private static String bandStyle(String extra) {
        return 'border:1px solid ' + C_STRONG + ';padding:6px 8px;background:' + C_BAND + ';color:' + C_TITLE +
               ';font-weight:bold;' + (extra == null ? '' : extra);
    }
    private static String sectionBar(String text) {
        return '<div style="background:' + C_BAR + ';color:' + C_WHITE + ';padding:6px 10px;' +
               'font-size:11.5px;font-weight:bold;letter-spacing:0.3px">' + esc(text) + '</div>';
    }

    // ------------------------------------------------------------------ blocks

    private static String letterhead(PgpPriceQuotationController.Quotation q) {
        List<String> lines = new List<String>();
        for (String l : COMPANY_ADDRESS) {
            lines.add(esc(l));
        }
        String mark = String.isNotBlank(q.logoUrl)
            ? '<img src="' + q.logoUrl + '" alt="PGP Glass" width="170" style="width:170px;height:auto;display:inline-block"/>'
            : '<div style="border:2px solid ' + C_BAR + ';padding:10px 12px;display:inline-block;text-align:center">' +
                  '<div style="font-size:18px;font-weight:bold;color:' + C_BAR + '">PGP</div>' +
                  '<div style="font-size:10px;letter-spacing:1px;color:' + C_MUTED + '">GLASS</div></div>';
        return '<table style="width:100%;border-collapse:collapse;border-bottom:2px solid ' + C_BRAND + '"><tr>' +
               '<td style="vertical-align:top;font-size:11.5px;line-height:1.55;color:' + C_INK + ';padding-bottom:10px">' +
               String.join(lines, '<br/>') + '</td>' +
               '<td style="vertical-align:top;text-align:right;width:190px;padding-bottom:10px">' + mark + '</td>' +
               '</tr></table>';
    }

    private static String title(PgpPriceQuotationController.Quotation q) {
        return '<h1 style="text-align:center;font-size:22px;font-weight:bold;color:' + C_TITLE + ';margin:14px 0 3px">' +
               'Price Quotation</h1>' +
               '<p style="text-align:center;font-size:11px;color:' + C_MUTED + ';margin:0 0 12px">' + esc(q.subtitle) + '</p>';
    }

    private static String headerGrid(PgpPriceQuotationController.Quotation q) {
        String rows = '';
        for (List<PgpPriceQuotationController.Cell> row : q.headerRows) {
            rows += '<tr>';
            for (PgpPriceQuotationController.Cell c : row) {
                rows += '<td style="border:1px solid ' + C_STRONG + ';padding:5px 8px;vertical-align:top;width:33.33%">' +
                        '<div style="font-size:9px;color:' + C_MUTED + ';margin-bottom:2px">' + esc(c.label) + '</div>' +
                        '<div style="font-weight:bold;color:' + C_INK + '">' + esc(c.value) + '</div></td>';
            }
            rows += '</tr>';
        }
        return '<table style="width:100%;border-collapse:collapse;font-size:11px;table-layout:fixed">' + rows + '</table>';
    }

    private static String emptyLines(String text) {
        return '<p style="margin-top:18px;font-size:11.5px;color:' + C_MUTED + '">' + text + '</p>';
    }

    private static String lineBlocks(PgpPriceQuotationController.Quotation q) {
        if (q.lines.isEmpty()) {
            return emptyLines('No line items on this quotation.');
        }
        String out = '';
        for (Integer i = 0; i < q.lines.size(); i++) {
            PgpPriceQuotationController.LineBlock line = q.lines[i];
            out += productBanner('Line Item', i, q.lines.size(), line) + '<div>' +
                   sectionBar('Product Details & Price Build-up') +
                   '<table style="width:100%;border-collapse:collapse;font-size:11px;table-layout:fixed">' +
                   pairRows(line.specRows) +
                   '<tr><td colspan="4" style="' + cellStyle('background:' + C_HEAD + ';font-weight:bold;color:' + C_TITLE) + '">' +
                   'Price build-up per 1,000 pieces</td></tr>' +
                   pairRows(line.priceRows) +
                   '<tr><td colspan="3" style="' + bandStyle(null) + '">Total Price per 1,000 pieces (before tax)</td>' +
                   '<td style="' + bandStyle('text-align:right') + '">' + esc(line.totalPrice) + '</td></tr>' +
                   pairRows(line.termRows) +
                   '</table></div>';
        }
        return out;
    }

    private static String moqBlocks(PgpPriceQuotationController.Quotation q) {
        if (q.lines.isEmpty()) {
            return emptyLines('No products on this quotation.');
        }
        String out = '';
        for (Integer i = 0; i < q.lines.size(); i++) {
            PgpPriceQuotationController.LineBlock line = q.lines[i];
            String label = String.isBlank(line.selectedTierLabel) ? 'No MOQ tier selected' : line.selectedTierLabel;
            out += productBanner('Product', i, q.lines.size(), line) + '<div>' +
                   sectionBar('Product Details') + pairTable(line.specRows) +
                   '<div style="margin-top:14px">' + sectionBar('MOQ Tier Pricing (per 1,000 pieces)') + tierTable(line) + '</div>' +
                   '<div style="margin-top:14px">' + sectionBar('Selected MOQ Tier & Commercial Terms') +
                   '<table style="width:100%;border-collapse:collapse;font-size:11px;table-layout:fixed">' +
                   '<tr><td style="' + bandStyle(null) + '">Selected MOQ Tier</td>' +
                   '<td style="' + bandStyle(null) + '">' + esc(label) + '</td>' +
                   '<td style="' + bandStyle(null) + '">Price per 1,000 pcs</td>' +
                   '<td style="' + bandStyle('text-align:right') + '">' + esc(line.totalPrice) + '</td></tr>' +
                   pairRows(line.commercialRows) + '</table></div>' +
                   '<div style="margin-top:14px">' + sectionBar('Pallet Configuration & Tooling') +
                   pairTable(line.logisticsRows) + '</div></div>';
        }
        return out;
    }

    private static String productBanner(String kind, Integer index, Integer count, PgpPriceQuotationController.LineBlock line) {
        return '<table style="width:100%;border-collapse:collapse;margin-top:' + (index == 0 ? 14 : 28) + 'px;' +
               'border-top:4px solid ' + C_BRAND + ';background:' + C_BANNER + ';page-break-inside:avoid"><tr>' +
               '<td style="width:46px;padding:8px 0 8px 10px;vertical-align:middle">' +
               '<div style="width:34px;height:34px;line-height:34px;text-align:center;background:' + C_BRAND + ';' +
               'color:' + C_WHITE + ';font-size:17px;font-weight:bold">' + (index + 1) + '</div></td>' +
               '<td style="padding:8px 10px;vertical-align:middle">' +
               '<div style="font-size:9.5px;font-weight:bold;color:' + C_BRAND + ';letter-spacing:1px">' +
               esc(kind.toUpperCase()) + ' ' + (index + 1) + ' OF ' + count + '</div>' +
               '<div style="font-size:15px;font-weight:bold;color:' + C_INK + '">' + esc(line.title) + '</div></td>' +
               '<td style="padding:8px 12px;vertical-align:middle;text-align:right;white-space:nowrap">' +
               '<div style="font-size:9.5px;color:' + C_MUTED + '">Quoted quantity</div>' +
               '<div style="font-size:13px;font-weight:bold">' + esc(line.quantity) + ' pcs</div></td>' +
               '</tr></table>';
    }

    private static String pairTable(List<List<PgpPriceQuotationController.Cell>> rows) {
        return '<table style="width:100%;border-collapse:collapse;font-size:11px;table-layout:fixed">' + pairRows(rows) + '</table>';
    }

    private static String tierTable(PgpPriceQuotationController.LineBlock line) {
        if (line.hasTiers != true) {
            return '<table style="width:100%;border-collapse:collapse;font-size:11px"><tr>' +
                   '<td style="' + cellStyle('color:' + C_MUTED) + '">No MOQ tiers are saved for this product. ' +
                   'Open Configure Quote, enter the MOQ quantities and save.</td></tr></table>';
        }
        Integer sel = line.selectedIndex == null ? -1 : line.selectedIndex;
        String headHtml = '<th style="' + cellStyle('background:' + C_HEAD + ';text-align:left;font-size:10px;color:' + C_MUTED) + '">Price component</th>';
        for (Integer i = 0; i < line.tierHeaders.size(); i++) {
            headHtml += '<th style="' + cellStyle((i == sel ? 'background:' + C_BAND + ';' : 'background:' + C_HEAD + ';') +
                    'text-align:right;font-size:10.5px;color:' + C_TITLE) + '">' + esc(line.tierHeaders[i]) +
                    (i == sel ? '<div style="font-size:8.5px;color:' + C_BRAND + ';font-weight:bold;letter-spacing:0.5px">SELECTED</div>' : '') +
                    '</th>';
        }
        String bodyRows = '';
        for (PgpPriceQuotationController.TierRow r : line.tierRows) {
            Boolean hl = r.highlight == true;
            if (hl && r.label != null && r.label.startsWith('Total')) {
                bodyRows += '<tr><td style="' + bandStyle(null) + '">' + esc(r.label) + '</td>';
                for (String v : r.values) {
                    bodyRows += '<td style="' + bandStyle('text-align:right') + '">' + esc(v) + '</td>';
                }
                bodyRows += '</tr>';
                continue;
            }
            String strong = hl ? 'font-weight:bold;' : '';
            bodyRows += '<tr><td style="' + cellStyle(strong) + '">' + esc(r.label) + '</td>';
            for (Integer i = 0; i < r.values.size(); i++) {
                bodyRows += '<td style="' + cellStyle((i == sel ? 'background:' + C_SOFT + ';' : '') + strong + 'text-align:right') + '">' +
                            esc(r.values[i]) + '</td>';
            }
            bodyRows += '</tr>';
        }
        return '<table style="width:100%;border-collapse:collapse;font-size:11px;table-layout:fixed"><tr>' + headHtml + '</tr>' + bodyRows + '</table>';
    }

    /** Label/value pairs, two per row across four columns (an odd last pair is padded). */
    private static String pairRows(List<List<PgpPriceQuotationController.Cell>> rows) {
        if (rows == null) {
            return '';
        }
        String out = '';
        for (List<PgpPriceQuotationController.Cell> row : rows) {
            out += '<tr>';
            for (PgpPriceQuotationController.Cell c : row) {
                out += '<td style="' + cellStyle('width:25%;background:' + C_LABEL_BG + ';color:' + C_MUTED) + '">' + esc(c.label) + '</td>' +
                       '<td style="' + cellStyle('width:25%;color:' + C_INK) + '">' + esc(c.value) + '</td>';
            }
            if (row.size() == 1) {
                out += '<td colspan="2" style="' + cellStyle(null) + '"></td>';
            }
            out += '</tr>';
        }
        return out;
    }

    private static String summary(PgpPriceQuotationController.Quotation q) {
        Boolean tooling = q.hasTooling != false;
        List<String> heads = new List<String>{ 'Line', 'Product', 'Quantity (pcs)', 'Price /1,000' };
        if (tooling) {
            heads.add('Tooling charge');
        }
        heads.add('Line value');
        String headHtml = '';
        for (Integer i = 0; i < heads.size(); i++) {
            headHtml += '<th style="' + cellStyle((i > 1 ? 'text-align:right' : 'text-align:left') + ';background:' + C_HEAD +
                    ';font-size:10px;color:' + C_MUTED) + '">' + esc(heads[i]) + '</th>';
        }
        String bodyRows = '';
        for (Integer i = 0; i < q.lines.size(); i++) {
            PgpPriceQuotationController.LineBlock line = q.lines[i];
            bodyRows += '<tr><td style="' + cellStyle(null) + '">' + (i + 1) + '</td>' +
                        '<td style="' + cellStyle(null) + '">' + esc(line.title) + '</td>' +
                        '<td style="' + cellStyle('text-align:right') + '">' + esc(line.quantity) + '</td>' +
                        '<td style="' + cellStyle('text-align:right') + '">' + esc(line.totalPrice) + '</td>' +
                        (tooling ? '<td style="' + cellStyle('text-align:right') + '">' + esc(line.tooling) + '</td>' : '') +
                        '<td style="' + cellStyle('text-align:right;font-weight:bold') + '">' + esc(line.lineValue) + '</td></tr>';
        }
        String totalRow = '<tr><td colspan="2" style="' + bandStyle(null) + '">Total</td>' +
                          '<td style="' + bandStyle('text-align:right') + '">' + esc(q.totalQuantity) + '</td>' +
                          '<td style="' + bandStyle(null) + '"></td>' +
                          (tooling ? '<td style="' + bandStyle('text-align:right') + '">' + esc(q.toolingTotal) + '</td>' : '') +
                          '<td style="' + bandStyle('text-align:right') + '">' + esc(q.goodsValue) + '</td></tr>';
        return '<div style="margin-top:22px">' + sectionBar('Quotation Summary') +
               '<table style="width:100%;border-collapse:collapse;font-size:11px"><tr>' + headHtml + '</tr>' + bodyRows + totalRow + '</table></div>';
    }

    private static String totalRow(String label, String value, Boolean bold) {
        String weight = bold ? ';font-weight:bold' : '';
        return '<tr><td style="' + cellStyle('width:70%' + weight) + '">' + esc(label) + '</td>' +
               '<td style="' + cellStyle('text-align:right' + weight) + '">' + esc(value) + '</td></tr>';
    }

    private static String totals(PgpPriceQuotationController.Quotation q) {
        return '<table style="width:100%;border-collapse:collapse;font-size:11.5px;margin-top:12px">' +
               totalRow('Glass and decoration value', q.goodsValue, false) +
               (q.hasTooling != false ? totalRow('Development and tooling charges', q.toolingTotal, false) : '') +
               totalRow('Total price before tax', q.netBeforeTax, true) +
               totalRow((String.isBlank(q.taxName) ? 'GST' : q.taxName) + ' at ' + q.gstLabel, q.gstAmount, false) +
               (q.hasTariff == true ? totalRow(q.tariffLabel, q.tariffAmount, false) : '') +
               '<tr><td style="' + bandStyle('padding:9px 10px;font-size:13px;border-top:2px solid ' + C_BRAND) + '">Total price after taxes</td>' +
               '<td style="' + bandStyle('padding:9px 10px;text-align:right;font-size:16px;border-top:2px solid ' + C_BRAND) + '">' + esc(q.grandTotal) + '</td></tr>' +
               '<tr><td colspan="2" style="' + cellStyle('font-size:10.5px;color:' + C_MUTED) + '">Amount in words: ' + esc(q.totalWords) + '</td></tr>' +
               // pallet charged separately: shown apart, not part of the total (29-Oct-2026)
               (q.hasPalletCharge == true ? totalRow('Pallet charges (charged separately, not included in the total above)', q.palletChargeTotal, false) : '') +
               '</table>';
    }

    private static String signatureBox(String heading, List<String> lines) {
        List<String> parts = new List<String>();
        for (String l : lines) {
            parts.add(esc(l) + ': ______________________');
        }
        return '<td style="border:1px solid ' + C_STRONG + ';padding:12px 14px;width:50%;vertical-align:top">' +
               '<div style="font-size:12px;font-weight:bold;color:' + C_TITLE + ';margin-bottom:24px">' + esc(heading) + '</div>' +
               '<div style="font-size:11px;line-height:2.3;color:' + C_MUTED + '">' + String.join(parts, '<br/>') + '</div></td>';
    }

    private static String signatures(PgpPriceQuotationController.Quotation q) {
        String customer = String.isNotBlank(q.customerName) ? 'Customer Acceptance - ' + q.customerName : 'Customer Acceptance';
        return '<table style="width:100%;border-collapse:collapse;margin-top:24px;page-break-inside:avoid"><tr>' +
               signatureBox(customer, new List<String>{ 'Authorised signature', 'Printed name and title', 'Date' }) +
               signatureBox('For PGP Glass Private Limited', new List<String>{ 'Authorised signature', 'Marketing executive', 'Date' }) +
               '</tr></table>';
    }

    private static String footer(PgpPriceQuotationController.Quotation q) {
        return '<table style="width:100%;border-collapse:collapse;margin-top:14px;font-size:9.5px;color:' + C_MUTED +
               ';border-top:1px solid ' + C_LINE + '"><tr>' +
               '<td style="padding-top:4px">' + esc(q.footerText) + '</td>' +
               '<td style="padding-top:4px;text-align:right">PGP Glass Private Limited &middot; Commercially confidential</td>' +
               '</tr></table>';
    }

    // ============================================================ [USA] US PDF
    // Blocks A-F from the US wireframe. Table-based HTML only (Blob.toPdf subset).
    // No tax row and no amount-in-words (UFRS-22); USD; internal fields never printed.

    private static final String US_LINE = '#222222';

    private static final String US_SOFT = '#c3c3c3';
    private static final String US_GREY = '#6b6b6b';

    private static String u(PgpPriceQuotationController.Quotation q, String key) {
        String v = (q.us == null) ? null : q.us.get(key);
        return v == null ? '' : v.escapeHtml4();
    }

    /** Raw map value (unescaped) for the form helpers that render their own blank box. */
    private static String raw(PgpPriceQuotationController.Quotation q, String key) {
        return (q.us == null) ? null : q.us.get(key);
    }

    /** A value for a form field: the bold value, or just a blank box when empty. */
    private static String uval(String value) {
        return String.isBlank(value)
            ? '&nbsp;'
            : '<span style="font-weight:bold">' + esc(value) + '</span>';
    }

    public static String usBody(PgpPriceQuotationController.Quotation q) {
        return '<div style="font-family:Arial,Helvetica,sans-serif;font-size:10.5px;color:#1a1a1a;line-height:1.4">' +
               usLetterhead(q) + usBlockA(q) + usBlockB(q) + usBlockC(q) +
               usBlockD(q) +
               // UFRS-35: Terms & Conditions must print on their own page
               '<div style="page-break-before:always"></div>' +
               usBlockE(q) + usBlockF(q) + '</div>';
    }

    private static String usLetterhead(PgpPriceQuotationController.Quotation q) {
        String mark = String.isNotBlank(q.logoUrl)
            ? '<img src="' + q.logoUrl + '" alt="PGP Glass" width="135" style="width:135px;height:auto"/>'
            : '<div style="border:2px solid ' + C_BAR + ';padding:8px 10px;text-align:center">' +
                  '<div style="font-size:16px;font-weight:bold;color:' + C_BAR + '">PGP</div></div>';
        return '<table style="width:100%;border-collapse:collapse;margin-bottom:6px"><tr>' +
               '<td style="vertical-align:top;font-size:9px;color:' + US_GREY + ';line-height:1.5">' +
                   '<span style="font-size:12px;font-weight:bold;color:#1a1a1a">PGP Glass USA, Inc.</span><br/>' +
                   '[Street &middot; City, State ZIP]<br/>t [phone] &nbsp;&middot;&nbsp; f [fax]</td>' +
               '<td style="vertical-align:top;text-align:right;width:160px">' + mark + '</td></tr></table>' +
               '<div style="border-top:2px solid ' + C_BRAND + '"></div>' +
               '<div style="text-align:center;font-size:15px;font-weight:bold;letter-spacing:1.5px;margin:9px 0 2px">PRICE QUOTATION</div>';
    }

    /** Clean section header: a brand letter badge, a title, and a hairline rule across. */
    private static String usSection(String letter, String title) {
        return '<table style="width:100%;border-collapse:collapse;margin:13px 0 5px"><tr>' +
               '<td style="width:17px;vertical-align:middle">' +
                   '<div style="background:' + C_BRAND + ';color:#fff;width:15px;height:15px;line-height:15px;text-align:center;font-size:9.5px;font-weight:bold">' + letter + '</div></td>' +
               '<td style="vertical-align:middle;padding-left:6px;white-space:nowrap;font-size:9.5px;font-weight:bold;letter-spacing:0.6px;color:#333">' + esc(title) + '</td>' +
               '<td style="vertical-align:middle;padding-left:9px;width:99%"><div style="border-top:1px solid #d8d8d8"></div></td>' +
               '</tr></table>';
    }

    /** Header-grid cell: small grey label on top, value (or blank line) below. */
    private static String uc(String label, String value, Integer span) {
        return '<td colspan="' + span + '" style="border:1px solid ' + US_LINE + ';padding:3px 7px;vertical-align:top">' +
               '<div style="font-size:7.3px;color:' + US_GREY + ';text-transform:uppercase;letter-spacing:0.3px;margin-bottom:1px">' + esc(label) + '</div>' +
               '<div style="font-size:10px;color:#111;min-height:13px">' + uval(value) + '</div></td>';
    }

    private static String usBlockA(PgpPriceQuotationController.Quotation q) {
        String rows =
            '<tr>' + uc('Customer Number', raw(q, 'customerNo'), 2) + uc('Customer Name', raw(q, 'customerName'), 2) + uc('Quotation Date', raw(q, 'quotationDate'), 1) + uc('Quotation Number', raw(q, 'quotationNo'), 1) + '</tr>' +
            '<tr>' + uc('Customer Contact', raw(q, 'contact'), 2) + uc('Part Description', raw(q, 'partDesc'), 2) + uc('Plant of Mfg.', raw(q, 'plant'), 1) + uc('Project Number', raw(q, 'projectNo'), 1) + '</tr>' +
            '<tr>' + uc('Drawing / MRN / Mat. #', raw(q, 'matNo'), 2) + uc('Material', 'Glass', 1) + uc('Glass Type', raw(q, 'glassType'), 1) + uc('Market Segment', raw(q, 'marketSegment'), 1) + uc('Sales Representative', raw(q, 'salesRep'), 1) + '</tr>' +
            '<tr>' + uc('wt / ozs.', raw(q, 'wtOz'), 1) + uc('wt / grams', raw(q, 'wtGrams'), 1) + uc('Sort', raw(q, 'sort'), 2) + uc('Glass Colour', raw(q, 'glassColor'), 1) + uc('Prior Quotation #', raw(q, 'priorQuote'), 1) + '</tr>' +
            '<tr>' + uc('PDS', raw(q, 'pds'), 1) + uc('Fire Polish', raw(q, 'firePolish'), 1) + uc('Neck Finish', raw(q, 'neckFinish'), 2) + uc('Customer Service', raw(q, 'csr'), 2) + '</tr>';
        return usSection('A', 'CUSTOMER & PRODUCT') +
               '<table style="width:100%;border-collapse:collapse;table-layout:fixed">' + rows + '</table>';
    }

    private static String usBlockB(PgpPriceQuotationController.Quotation q) {
        Integer cols = (q.usMoq == null) ? 0 : q.usMoq.size();
        String cb = 'border:1px solid ' + US_LINE + ';padding:5px 9px';
        String rel = '', price = '', incl = '';
        Boolean hasIncl = false;
        if (cols > 0) {
            for (List<String> t : q.usMoq) {
                rel += '<td style="' + cb + ';text-align:right">' + esc(t[1]) + '</td>';
                price += '<td style="' + cb + ';text-align:right;font-weight:bold">' + esc(t[2]) + '</td>';
                String tincl = (t.size() > 3) ? t[3] : '';
                if (String.isNotBlank(tincl)) {
                    hasIncl = true;
                }
                incl += '<td style="' + cb + ';text-align:right">' + (String.isBlank(tincl) ? '&nbsp;' : esc(tincl)) + '</td>';
            }
        } else {
            rel = '<td style="' + cb + '">&nbsp;</td>';
            price = '<td style="' + cb + '">&nbsp;</td>';
            cols = 1;
        }
        String lc = cb + ';width:235px;font-weight:bold;color:#444;letter-spacing:0.2px';
        String lc2 = cb + ';font-weight:bold;color:#444';
        // UFRS-22: show the glass price including tariff beside the glass price (only when a tariff applies)
        String inclRow = hasIncl
            ? '<tr><td style="' + lc2 + '">GLASS PRICE INCL. TARIFF / M</td>' + incl + '</tr>'
            : '';
        return usSection('B', 'QUANTITIES & PRICES') +
            '<table style="width:100%;border-collapse:collapse;font-size:10.5px;margin-bottom:4px">' +
            '<tr><td style="' + lc + '">RELEASE QUANTITY (PER M)</td>' + rel + '</tr>' +
            '<tr><td style="' + lc2 + '">GLASS PRICE / M</td>' + price + '</tr>' +
            inclRow +
            '<tr><td style="' + lc2 + '">ANNUAL QUANTITY COMMITMENT</td><td colspan="' + cols + '" style="' + cb + '">' + uval(raw(q, 'annualQty')) + '</td></tr>' +
            '<tr><td style="' + lc2 + '">PALLETS</td><td colspan="' + cols + '" style="' + cb + '">' + uval(raw(q, 'palletPrice')) + '</td></tr>' +
            '<tr><td style="' + lc2 + '">PACKAGING</td><td colspan="' + cols + '" style="' + cb + '">' + uval(raw(q, 'packaging')) + '</td></tr>' +
            // UFRS-25/33/48: container quantities from the line's Unit of Measure
            '<tr><td style="' + lc2 + '">QUANTITY PER PALLET</td><td colspan="' + cols + '" style="' + cb + '">' + uval(raw(q, 'qtyPerPallet')) + '</td></tr>' +
            '<tr><td style="' + lc2 + '">PALLETS PER 40\' FCL</td><td colspan="' + cols + '" style="' + cb + '">' + uval(raw(q, 'palletsPerFcl')) + '</td></tr>' +
            '<tr><td style="' + lc2 + '">QUANTITY PER 40\' FCL</td><td colspan="' + cols + '" style="' + cb + '">' + uval(raw(q, 'qtyPerFcl')) + '</td></tr>' +
            '</table>';
    }

    private static String usBlockC(PgpPriceQuotationController.Quotation q) {
        String tooling = q.us == null ? '' : q.us.get('tooling');
        if (String.isBlank(tooling) || tooling.replaceAll('[^0-9]', '') == '' || tooling.contains('0.00')) {
            return '';
        }
        String row = 'padding:4px 8px;border-bottom:1px solid #eef0f2';
        return usSection('C', 'MOLD PARTICIPATION') +
            '<table style="width:100%;border-collapse:collapse;border:1px solid ' + US_LINE + ';font-size:10.5px;margin-bottom:4px">' +
            '<tr><td style="width:270px;' + row + '">Unit tool price incl. sampling</td><td style="' + row + ';text-align:right">' + esc(tooling) + '</td></tr>' +
            '<tr><td style="' + row + '">Production mold pricing</td><td style="' + row + ';text-align:right">' + uval(null) + '</td></tr>' +
            '<tr><td style="padding:4px 8px;font-weight:bold">Total mold cost</td><td style="padding:4px 8px;text-align:right;font-weight:bold">' + esc(tooling) + '</td></tr>' +
            '</table>';
    }

    private static String usBlockD(PgpPriceQuotationController.Quotation q) {
        String tRec = u(q, 'tariffRecovery');
        Boolean hasTariff = tRec != null && tRec.equalsIgnoreCase('Yes');
        String tariffPct = u(q, 'tariffPct');
        String tariffAmt = u(q, 'tariffAmount');
        String incoLoc = u(q, 'incoLocation');
        String incoLocId = u(q, 'incoLocationId');
        String locText = incoLoc + (String.isBlank(incoLocId) ? '' : (String.isBlank(incoLoc) ? '' : ', ') + 'ID ' + incoLocId);
        String delivery = u(q, 'incoTerm') + (String.isBlank(locText) ? '' : ' (' + locText + ')') +
                          ' from ' + u(q, 'shippingFrom') + ' to ' + u(q, 'shipTo');
        String aql = String.isBlank(u(q, 'aql')) ? 'PGP Standard AQL Program applies.' : ('AQL: ' + u(q, 'aql'));
        String special = u(q, 'specialConditions');
        String cb = 'border:1px solid ' + US_LINE + ';padding:5px 9px;vertical-align:top';
        String lbl = cb + ';width:160px;font-weight:bold;color:#444';
        // UFRS-22: separate priced tariff line, shown only when Tariff recovery = Yes
        String tariffRow = hasTariff
            ? ('<tr><td style="' + lbl + '">Import tariff</td><td style="' + cb + '">' +
               esc('Glass price plus ' + (String.isBlank(tariffPct) ? 'tariff' : tariffPct + ' tariff') +
                   (String.isBlank(tariffAmt) ? '' : ' (' + tariffAmt + ')') +
                   ', recovered on the customer price. Based on the tariff in effect when the shipment arrives in ' + (q.region == 'Canada' ? 'Canada' : 'the United States') + '.') +
               '</td></tr>')
            : '';
        String specialRow = String.isBlank(special) ? ''
            : ('<tr><td style="' + lbl + '">Special conditions</td><td style="' + cb + '">' + esc(special) + '</td></tr>');
        return usSection('D', 'MAKE & SHIP') +
            '<table style="width:100%;border-collapse:collapse;font-size:10.5px;margin-bottom:4px">' +
            tariffRow +
            specialRow +
            '<tr><td style="' + lbl + '">Terms &amp; conditions</td><td style="' + cb + '">' + esc(delivery) + '<br/>' + esc(aql) + '<br/>' + uval(raw(q, 'tcTemplate')) + '<br/>All pricing net.</td></tr>' +
            '</table>';
    }

    private static String usBlockE(PgpPriceQuotationController.Quotation q) {
        // UFRS-35: payment / entity / tax wording from the region template when set (fallback to the US text)
        String pay = String.isNotBlank(u(q, 'paymentNote')) ? u(q, 'paymentNote')
                   : (String.isBlank(u(q, 'paymentTerms')) ? '[Payment terms]' : u(q, 'paymentTerms'));
        String entity = String.isBlank(u(q, 'entityName')) ? 'PGP Glass USA, Inc.' : u(q, 'entityName');
        String taxNote = u(q, 'taxNote');
        String validUntil = String.isBlank(u(q, 'validUntil')) ? '[date]' : u(q, 'validUntil');
        String box = 'padding:4px 7px;border-bottom:1px solid ' + US_LINE + ';font-size:8.5px;line-height:1.4';
        String taxRow = String.isBlank(taxNote) ? '' : ('<div style="' + box + '">' + esc(taxNote) + '</div>');
        return usSection('E', 'TERMS & CONDITIONS') +
            '<div style="border:1px solid ' + US_LINE + ';font-size:8.5px;margin-bottom:4px">' +
            '<div style="' + box + ';font-weight:bold">Mold, change part and fixture delivery times commence on receipt of both customer-signed approved drawings and a written purchase order.</div>' +
            '<div style="' + box + ';font-weight:bold">This offer is subject to final acceptance by ' + esc(entity) + ' and to the Standard Order Contract Terms and Conditions.</div>' +
            taxRow +
            '<div style="' + box + '"><b style="text-transform:uppercase">Molded part payment general terms and conditions</b><br/>1.&nbsp; ' + esc(pay) + ' F.O.B. plant of manufacture, freight collect.<br/>2.&nbsp; Prices are subject to change to reflect a pass-through of changes in material, colorant and other component costs.<br/>3.&nbsp; Validity of quotation is thirty (30) days from the quotation date (valid until ' + esc(validUntil) + ').</div>' +
            '<div style="padding:4px 7px;font-size:8.5px"><b style="text-transform:uppercase">Custom mold and fixture payment terms.</b>&nbsp; Standard tooling payment split, ownership of moulds and artwork, and one-year use clause apply.</div>' +
            '</div>';
    }

    private static String usBlockF(PgpPriceQuotationController.Quotation q) {
        String sigLine = '<div style="border-bottom:1px solid #777;height:14px;margin-top:9px"></div>';
        // UFRS-35: entity name and signatory come from the region template when set (fallback to the US defaults)
        String entity = String.isBlank(u(q, 'entityName')) ? 'PGP GLASS USA, INC.' : u(q, 'entityName').toUpperCase();
        String signatory = String.isBlank(u(q, 'signatory')) ? '[Authorised signatory], [title]' : u(q, 'signatory');
        String acc =
            '<table style="width:100%;border-collapse:collapse;border:1px solid ' + US_LINE + ';font-size:9.5px;margin-bottom:7px"><tr>' +
            '<td style="width:50%;border-right:1px solid ' + US_LINE + ';vertical-align:top">' +
            '<div style="text-align:center;border-bottom:1px solid ' + US_LINE + ';padding:3px;font-weight:bold;background:#f5f5f5">CUSTOMER ACCEPTANCE</div>' +
            '<div style="padding:7px 10px">' +
                '<div style="color:' + US_GREY + '">Authorized signature</div>' + sigLine +
                '<div style="color:' + US_GREY + ';margin-top:5px">Printed name &amp; title</div>' + sigLine +
                '<div style="color:' + US_GREY + ';margin-top:5px">Date</div>' + sigLine +
            '</div></td>' +
            '<td style="width:50%;vertical-align:top">' +
            '<div style="text-align:center;border-bottom:1px solid ' + US_LINE + ';padding:3px;font-weight:bold;background:#f5f5f5">' + esc(entity) + '</div>' +
            '<div style="padding:7px 10px">' +
                '<div style="color:' + US_GREY + '">By</div>' + sigLine +
                '<div style="color:' + US_GREY + ';margin-top:5px">' + esc(signatory) + '</div>' + sigLine +
            '</div></td>' +
            '</tr></table>';
        String dist = '<table style="width:100%;border-collapse:collapse;border:1px solid ' + US_LINE + ';font-size:8px;text-align:center;color:' + US_GREY + '"><tr>' +
            usDistCell('CUSTOMER') + usDistCell('SALESPERSON') + usDistCell('QUOTE BOOK') + usDistCell('PRODUCT DEVELOPMENT') +
            usDistCell('CSR') + usDistCell('MARKETING') + '<td style="padding:3px">PROJECT FILE</td></tr></table>';
        return usSection('F', 'ACCEPTANCE & DISTRIBUTION') + acc + dist +
            '<div style="font-size:8px;color:' + US_GREY + ';margin-top:4px">CORP MG 04 &middot; [form revision date]</div>';
    }

    private static String usDistCell(String text) {
        return '<td style="border-right:1px solid ' + US_LINE + ';padding:3px">' + esc(text) + '</td>';
    }
}