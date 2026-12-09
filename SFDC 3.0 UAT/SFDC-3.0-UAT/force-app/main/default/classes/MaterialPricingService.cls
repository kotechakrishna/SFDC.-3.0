/**
 * [NEW] Live SAP material-pricing fetch (restructured integration). For each distinct material on
 * a quote it sends { MATERIAL, Country_Code, Inco_Terms } (the keys CPI requested) to the
 * "Material_Pricing_Details" CPI endpoint and writes the returned prices onto the quote lines.
 *
 * Reuses the SAME credentials as the existing integration (Named Credentials SAP_Token + SAP_Endpoint)
 * but is fully self-contained: the original SAPIntegration / QuotePriceController / QuotePriceResponseHandler
 * are left untouched as backup. Inputs come from Quote.Country__c (from the Account) and Quote.Inco_Term__c;
 * the material is the line's Product2.ProductCode.
 */
public with sharing class MaterialPricingService {

    private static final Map<String, API_Endpoint__mdt> ENDPOINTS = API_Endpoint__mdt.getAll();
    private static final String ENDPOINT_KEY = 'Material_Pricing_Details';

    /**
     * Fetches SAP prices for every material on the quote and updates the matching lines.
     * Returns a short status message for the toast.
     */
    @AuraEnabled
    public static String fetchMaterialPricing(Id quoteId) {
        if (quoteId == null) {
            throw new AuraHandledException('No quote provided.');
        }
        List<Quote> qs = [SELECT Country__c, Inco_Term__c FROM Quote WHERE Id = :quoteId WITH USER_MODE LIMIT 1];
        if (qs.isEmpty()) {
            throw new AuraHandledException('Quote not found.');
        }
        Quote q = qs[0];
        if (String.isBlank(q.Country__c) || String.isBlank(q.Inco_Term__c)) {
            throw new AuraHandledException('Set the Country (from the account) and the Incoterm on the quote before fetching SAP prices.');
        }

        List<QuoteLineItem> lines = [
            SELECT Id, Product2.ProductCode FROM QuoteLineItem
            WHERE QuoteId = :quoteId AND Product2.ProductCode != null WITH USER_MODE
        ];
        if (lines.isEmpty()) {
            return 'No material lines to price.';
        }
        // group lines by material so each material is one callout
        Map<String, List<QuoteLineItem>> byMaterial = new Map<String, List<QuoteLineItem>>();
        for (QuoteLineItem li : lines) {
            String code = li.Product2.ProductCode;
            if (!byMaterial.containsKey(code)) {
                byMaterial.put(code, new List<QuoteLineItem>());
            }
            byMaterial.get(code).add(li);
        }

        String token = getAccessToken();
        if (String.isBlank(token)) {
            throw new AuraHandledException('Could not authenticate to SAP.');
        }

        List<QuoteLineItem> updates = new List<QuoteLineItem>();
        List<String> errors = new List<String>();
        Integer priced = 0;
        for (String matnr : byMaterial.keySet()) {
            try {
                // exact keys CPI asked for: MATERIAL, Country_Code, Inco_Terms
                String reqBody = JSON.serialize(new Map<String, String>{
                    'MATERIAL' => matnr,
                    'Country_Code' => q.Country__c,
                    'Inco_Terms' => q.Inco_Term__c
                });
                HttpResponse res = post(token, reqBody);
                if (res.getStatusCode() != 200) {
                    errors.add(matnr + ': HTTP ' + res.getStatusCode());
                    continue;
                }
                String err = MaterialPricingResponseHandler.apply(res.getBody(), byMaterial.get(matnr), updates);
                if (err != null) {
                    errors.add(matnr + ': ' + err);
                } else {
                    priced++;
                }
            } catch (Exception e) {
                errors.add(matnr + ': ' + e.getMessage());
            }
        }

        if (!updates.isEmpty()) {
            // system-mode DML: these SAP-sourced price fields are not rep-editable (mirrors the existing handler)
            Database.update(updates, false);
        }

        String msg = priced + ' material(s) priced, ' + updates.size() + ' line(s) updated.';
        if (!errors.isEmpty()) {
            msg += ' Issues: ' + String.join(errors, ' | ');
        }
        return msg;
    }

    /**
     * [NEW] Live Min/Max lookup for the SAP Pricing popup &mdash; returns the SAP band and NOTHING is stored.
     * { ok, status, currency, standard, conditions: { <COND>: { min, max } } } for one material.
     */
    @AuraEnabled
    public static Map<String, Object> getMaterialMinMax(Id quoteId, String material) {
        Map<String, Object> out = new Map<String, Object>{
            'ok' => false, 'status' => '', 'currency' => null, 'standard' => null, 'conditions' => new Map<String, Object>()
        };
        if (quoteId == null || String.isBlank(material)) {
            out.put('status', 'No material to price.');
            return out;
        }
        List<Quote> qs = [SELECT Country__c, Inco_Term__c FROM Quote WHERE Id = :quoteId WITH USER_MODE LIMIT 1];
        if (qs.isEmpty()) {
            out.put('status', 'Quote not found.');
            return out;
        }
        Quote q = qs[0];
        if (String.isBlank(q.Country__c) || String.isBlank(q.Inco_Term__c)) {
            out.put('status', 'Set the Country (from the account) and the Incoterm on the quote.');
            return out;
        }
        String token = getAccessToken();
        if (String.isBlank(token)) {
            out.put('status', 'Could not authenticate to SAP.');
            return out;
        }
        try {
            String body = JSON.serialize(new Map<String, String>{
                'MATERIAL' => material, 'Country_Code' => q.Country__c, 'Inco_Terms' => incoCode(q.Inco_Term__c)
            });
            HttpResponse res = post(token, body);
            if (res.getStatusCode() != 200) {
                out.put('status', 'HTTP ' + res.getStatusCode());
                return out;
            }
            return MaterialPricingResponseHandler.parseMinMax(res.getBody());
        } catch (Exception e) {
            out.put('status', e.getMessage());
            return out;
        }
    }

    /** SAP wants the 3-char incoterm code (I_INCO1), so take the leading token of the quote's incoterm label. */
    @TestVisible
    private static String incoCode(String inco) {
        if (String.isBlank(inco)) {
            return inco;
        }
        String s = inco.trim();
        Integer sp = s.indexOf(' ');
        if (sp > 0) {
            s = s.substring(0, sp);
        }
        return s.toUpperCase();
    }

    /** OAuth client-credentials token from CPI (same Named Credential as the existing integration). */
    @TestVisible
    private static String getAccessToken() {
        try {
            HttpRequest req = new HttpRequest();
            req.setEndpoint('callout:SAP_Token');
            req.setMethod('POST');
            req.setHeader('Content-Type', 'application/x-www-form-urlencoded');
            req.setBody('grant_type=client_credentials');
            HttpResponse res = new Http().send(req);
            if (res.getStatusCode() == 200) {
                Map<String, Object> t = (Map<String, Object>) JSON.deserializeUntyped(res.getBody());
                return (String) t.get('access_token');
            }
        } catch (Exception e) {
            // fall through to null
        }
        return null;
    }

    /** POST one material request to the Material_Pricing_Details CPI endpoint. */
    private static HttpResponse post(String token, String body) {
        HttpRequest req = new HttpRequest();
        req.setEndpoint('callout:SAP_Endpoint/' + ENDPOINTS.get(ENDPOINT_KEY).Endpoint_URL__c);
        req.setMethod('POST');
        req.setHeader('Authorization', 'Bearer ' + token);
        req.setHeader('Content-Type', 'application/json');
        req.setTimeout(120000);
        req.setBody(body);
        return new Http().send(req);
    }
}