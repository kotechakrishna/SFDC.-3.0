/**
 * [NEW] Parses the CPI "Material_Pricing_Details" response and maps the returned SAP price
 * conditions onto the quote's line items. Brand-new handler for the restructured integration;
 * the original QuotePriceResponseHandler (A000..J000 contract) is left untouched as backup.
 *
 * Response shape (from the ZGBSDFM_SFDC_ZBPR_MINMAX WSDL, surfaced by CPI as JSON):
 *   { "ES_RETURN": { "TYPE": "S|E|A", "MESSAGE": "..." },
 *     "ET_RESULT": { "item": [ { "MATERIAL": "...", "CURRENCY": "INR",
 *                                "STANDARD_PRICE": "..", "ZBPR": "..", "ZINL": "..",
 *                                "ZOTH": "..", "ZDPC": "..", "ZMAT": "..", "ZHFS": "..", "ZDCS": ".." } ] } }
 * Parsed untyped so numeric values survive whether CPI emits them as strings or numbers.
 */
public with sharing class MaterialPricingResponseHandler {

    /**
     * SAP condition -> QuoteLineItem field. CONFIRMED mappings only; the remaining Z-codes
     * (ZOTH, ZDPC, ZMAT, ZHFS, ZDCS) are parsed but intentionally NOT written until PGP/CPI
     * confirm each code's meaning and target field. Add them here once confirmed.
     */
    private static final Map<String, Schema.SObjectField> COND_MAP = new Map<String, Schema.SObjectField>{
        'STANDARD_PRICE' => QuoteLineItem.Standard_Price_1000_Pcs__c, // Standard / Budgeted price
        'ZBPR'           => QuoteLineItem.Base_Price_PGL__c,          // Base (customer) price
        'ZINL'           => QuoteLineItem.Inland_India_Charges__c     // Inland charges
    };

    /**
     * Applies one material's response to its quote lines, adding the lines to be updated to `updates`.
     * Returns an error message, or null on success.
     */
    public static String apply(String body, List<QuoteLineItem> linesForMaterial, List<QuoteLineItem> updates) {
        if (String.isBlank(body)) {
            return 'empty response';
        }
        Map<String, Object> root;
        try {
            root = (Map<String, Object>) JSON.deserializeUntyped(body);
        } catch (Exception e) {
            return 'unparseable response';
        }
        // CPI wraps the payload in an envelope key (e.g. "n0:ZGBSDFM_SFDC_ZBPR_MINMAXResponse") -> unwrap it
        root = unwrap(root);

        // SAP status: capture the message; TYPE E (error) / A (abort) -> fail immediately
        Object esr = root.get('ES_RETURN');
        String sapMsg;
        if (esr instanceof Map<String, Object>) {
            String type = str(((Map<String, Object>) esr).get('TYPE'));
            sapMsg = str(((Map<String, Object>) esr).get('MESSAGE'));
            if (type == 'E' || type == 'A') {
                return String.isBlank(sapMsg) ? 'SAP error' : sapMsg;
            }
        }

        List<Object> items = itemsOf(root.get('ET_RESULT'));
        if (items == null || items.isEmpty()) {
            // e.g. TYPE 'W' "No ZBPR condition found ..." with ET_RESULT = "" -> surface SAP's own message
            return String.isBlank(sapMsg) ? 'no price returned' : sapMsg;
        }
        Map<String, Object> row = (Map<String, Object>) items[0]; // one material per call

        for (QuoteLineItem li : linesForMaterial) {
            QuoteLineItem upd = new QuoteLineItem(Id = li.Id);
            Boolean wrote = false;
            for (String cond : COND_MAP.keySet()) {
                if (row.containsKey(cond)) {
                    Decimal d = toNumber(str(row.get(cond)));
                    if (d != null) {
                        upd.put(COND_MAP.get(cond), d);
                        wrote = true;
                    }
                }
            }
            if (wrote) {
                updates.add(upd);
            }
        }
        return null;
    }

    /** SAP condition codes we read out of each MIN/MAX row (future codes are harmless when absent). */
    private static final List<String> CONDITION_CODES = new List<String>{
        'ZBPR', 'ZINL', 'ZOTH', 'ZDPC', 'ZMAT', 'ZHFS', 'ZDCS', 'ZADF', 'ZRFC', 'ZPAC', 'ZPAL'
    };

    /**
     * Parses the MIN/MAX response into a display structure for the SAP Pricing popup &mdash; NOTHING is stored.
     * Returns { ok, status, currency, standard, conditions: { <COND>: { min, max } } }.
     */
    public static Map<String, Object> parseMinMax(String body) {
        Map<String, Object> out = new Map<String, Object>{
            'ok' => false, 'status' => null, 'currency' => null, 'standard' => null,
            'conditions' => new Map<String, Object>()
        };
        if (String.isBlank(body)) {
            out.put('status', 'empty response');
            return out;
        }
        Map<String, Object> root;
        try {
            root = (Map<String, Object>) JSON.deserializeUntyped(body);
        } catch (Exception e) {
            out.put('status', 'unparseable response');
            return out;
        }
        root = unwrap(root);

        Object esr = root.get('ES_RETURN');
        if (esr instanceof Map<String, Object>) {
            out.put('status', str(((Map<String, Object>) esr).get('MESSAGE')));
        }

        List<Object> items = itemsOf(root.get('ET_RESULT'));
        if (items == null || items.isEmpty()) {
            return out; // ok stays false; status carries SAP's own message (e.g. "No ZBPR condition found ...")
        }

        Map<String, Object> conds = (Map<String, Object>) out.get('conditions');
        for (Object o : items) {
            if (!(o instanceof Map<String, Object>)) {
                continue;
            }
            Map<String, Object> item = (Map<String, Object>) o;
            String key = 'MAX'.equalsIgnoreCase(str(item.get('REC_TYPE'))) ? 'max' : 'min';
            if (out.get('currency') == null) {
                out.put('currency', str(item.get('CURRENCY')));
            }
            if (out.get('standard') == null) {
                Decimal sp = toNumber(str(item.get('STANDARD_PRICE')));
                if (sp != null) {
                    out.put('standard', sp);
                }
            }
            for (String c : CONDITION_CODES) {
                if (item.containsKey(c)) {
                    Decimal d = toNumber(str(item.get(c)));
                    if (d != null) {
                        if (!conds.containsKey(c)) {
                            conds.put(c, new Map<String, Object>());
                        }
                        ((Map<String, Object>) conds.get(c)).put(key, d);
                    }
                }
            }
        }
        out.put('ok', true);
        return out;
    }

    /** Unwraps the CPI envelope: if ES_RETURN/ET_RESULT aren't at the root, find the child map that holds them. */
    private static Map<String, Object> unwrap(Map<String, Object> root) {
        if (root.containsKey('ES_RETURN') || root.containsKey('ET_RESULT')) {
            return root;
        }
        for (Object v : root.values()) {
            if (v instanceof Map<String, Object>) {
                Map<String, Object> m = (Map<String, Object>) v;
                if (m.containsKey('ES_RETURN') || m.containsKey('ET_RESULT')) {
                    return m;
                }
            }
        }
        return root;
    }

    /** ET_RESULT may be { item: [...] }, { item: {...} }, a bare list, "" / null. */
    private static List<Object> itemsOf(Object etResult) {
        if (etResult instanceof List<Object>) {
            return (List<Object>) etResult;
        }
        if (etResult instanceof Map<String, Object>) {
            Object item = ((Map<String, Object>) etResult).get('item');
            if (item instanceof List<Object>) {
                return (List<Object>) item;
            }
            if (item instanceof Map<String, Object>) {
                return new List<Object>{ item };
            }
        }
        return null;
    }

    private static String str(Object o) {
        return o == null ? null : String.valueOf(o);
    }

    /** SAP number text to Decimal: blank -> null, commas removed, trailing minus ("12.00-") = negative. */
    @TestVisible
    private static Decimal toNumber(String raw) {
        if (String.isBlank(raw)) {
            return null;
        }
        String s = raw.trim().replace(',', '');
        Boolean negative = s.endsWith('-');
        if (negative) {
            s = s.removeEnd('-');
        }
        try {
            Decimal d = Decimal.valueOf(s);
            return negative ? -d : d;
        } catch (Exception e) {
            return null;
        }
    }
}