/**
 * Backs the "Configure Output Tax" Account quick action (accountOutputTax LWC):
 *  - getAccountOutputTax: the Account's saved Output Tax rows (Account level, no Sales Area)
 *  - fetchOutputTax: calls SAP (API_Endpoint__mdt "Output_Tax") with the customer code and all the Account's Sales Areas
 *  - saveAccountOutputTax: upserts the rows; the user only fills Tax Classification
 * Uses the same token + callout pattern as SAPIntegration.
 */
public with sharing class SAPOutputTaxService {

    @TestVisible private static final String ENDPOINT_NAME = 'Output_Tax';
    @TestVisible private static final String APPROVAL_PENDING_MESSAGE =
        'This Account is pending approval, so Output Tax cannot be changed until the approval is complete.';

    public class ScreenData {
        @AuraEnabled public String customerCode;
        @AuraEnabled public Boolean approvalPending = false;
        @AuraEnabled public List<Row> rows = new List<Row>();
    }

    // Response keys accepted for each column (descriptive names first, then SAP technical names)
    private static final Map<String, List<String>> KEYS = new Map<String, List<String>>{
        'customerCode' => new List<String>{ 'CUSTOMER_CODE', 'CUSTOMER', 'KUNNR' },
        'countryCode' => new List<String>{ 'COUNTRY_CODE', 'COUNTRY', 'ALAND' },
        'countryDesc' => new List<String>{ 'COUNTRY_DESC', 'COUNTRY_DESCRIPTION', 'LANDX' },
        'conditionType' => new List<String>{ 'TAX_CONDITION_TYPE', 'CONDITION_TYPE', 'TATYP' },
        'conditionTypeDesc' => new List<String>{ 'TAX_CONDITION_TYPE_DESCRIPTION', 'TAX_CONDITION_TYPE_DESC', 'CONDITION_TYPE_DESC', 'VTEXT' },
        'classification' => new List<String>{ 'TAX_CLASSIFICATION', 'TAXKD' },
        'taxDesc' => new List<String>{ 'TAX_CLASSIFICATION_DESC', 'TAX_DESCRIPTION', 'TAX_DESC', 'VTEXT_TAX' }
    };

    public class Result {
        @AuraEnabled public Boolean success = false;
        @AuraEnabled public String message;
        @AuraEnabled public List<Row> rows = new List<Row>();
    }

    public class Row {
        @AuraEnabled public Id id { get; set; }
        @AuraEnabled public String customerCode { get; set; }
        @AuraEnabled public String countryCode { get; set; }
        @AuraEnabled public String countryDesc { get; set; }
        @AuraEnabled public String conditionType { get; set; }
        @AuraEnabled public String conditionTypeDesc { get; set; }
        @AuraEnabled public String classification { get; set; }
        @AuraEnabled public String taxDesc { get; set; }
    }

    // Account-level Output Tax rows (Sales Area blank) plus what the screen needs to know about the Account
    @AuraEnabled
    public static ScreenData getAccountOutputTax(Id accountId) {
        try {
            Account acc = [SELECT AccountNumber, Approval_Pending__c FROM Account WHERE Id = :accountId WITH USER_MODE];
            ScreenData data = new ScreenData();
            data.customerCode = acc.AccountNumber;
            data.approvalPending = acc.Approval_Pending__c == true;
            for (Output_Tax__c tax : [
                SELECT Id, Customer_Code__c, Country_Code__c, Country_Desc__c, Tax_Condition_Type_Code__c,
                    Tax_Condition_Type_Description__c, Tax_Classification_Code__c, Tax_Description__c
                FROM Output_Tax__c
                WHERE Account__c = :accountId AND Sales_Area__c = null
                WITH USER_MODE
                ORDER BY Country_Code__c, Tax_Condition_Type_Code__c
            ]) {
                Row row = new Row();
                row.id = tax.Id;
                row.customerCode = tax.Customer_Code__c;
                row.countryCode = tax.Country_Code__c;
                row.countryDesc = tax.Country_Desc__c;
                row.conditionType = tax.Tax_Condition_Type_Code__c;
                row.conditionTypeDesc = tax.Tax_Condition_Type_Description__c;
                row.classification = tax.Tax_Classification_Code__c;
                row.taxDesc = tax.Tax_Description__c;
                data.rows.add(row);
            }
            return data;
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    /**
     * Sends the Account's SAP customer code (blank for a new customer) and all its Sales Areas in one request:
     * {"CUSTOMER_CODE": "...", "SALES_AREAS": [{"SALES_ORG", "DISTRIBUTION_CHANNEL", "DIVISION"}, ...]}
     * Never throws: any failure comes back as success = false with a message for the user.
     */
    @AuraEnabled
    public static Result fetchOutputTax(Id accountId) {
        Result result = new Result();
        try {
            Account acc = [SELECT AccountNumber FROM Account WHERE Id = :accountId WITH USER_MODE];
            String customerCode = String.isBlank(acc.AccountNumber) ? '' : acc.AccountNumber;
            List<Map<String, String>> salesAreas = new List<Map<String, String>>();
            for (Sales_Area__c sa : [
                SELECT Sales_Org__c, Distribution_Channel__c, Division__c
                FROM Sales_Area__c
                WHERE Account__c = :accountId
                    AND Sales_Org__c != null AND Distribution_Channel__c != null AND Division__c != null
                WITH USER_MODE
                ORDER BY Sales_Org__c, Distribution_Channel__c, Division__c
            ]) {
                salesAreas.add(new Map<String, String>{
                    'SALES_ORG' => sa.Sales_Org__c,
                    'DISTRIBUTION_CHANNEL' => sa.Distribution_Channel__c,
                    'DIVISION' => sa.Division__c
                });
            }
            if (String.isBlank(customerCode) && salesAreas.isEmpty()) {
                result.message = 'Add at least one Sales Area to this Account (or sync it to SAP) before configuring Output Tax.';
                return result;
            }
            API_Endpoint__mdt endpoint = API_Endpoint__mdt.getInstance(ENDPOINT_NAME);
            if (endpoint == null || String.isBlank(endpoint.Endpoint_URL__c)) {
                result.message = 'The API Endpoint "' + ENDPOINT_NAME + '" is not configured.';
                return result;
            }
            String accessToken = SAPIntegration.getAccessToken();
            if (String.isBlank(accessToken)) {
                result.message = 'Error getting access to SAP.';
                return result;
            }

            HttpRequest req = new HttpRequest();
            req.setEndpoint('callout:SAP_Endpoint/' + endpoint.Endpoint_URL__c);
            req.setMethod('POST');
            req.setHeader('Authorization', 'Bearer ' + accessToken);
            req.setHeader('Content-Type', 'application/json');
            req.setTimeout(60000);
            req.setBody(JSON.serialize(new Map<String, Object>{
                'CUSTOMER_CODE' => customerCode,
                'SALES_AREAS' => salesAreas
            }));
            HttpResponse res = new Http().send(req);

            if (res.getStatusCode() != 200) {
                result.message = 'SAP returned an error (' + res.getStatusCode() + '): ' + sapMessage(res.getBody(), res.getStatus());
                return result;
            }
            result.rows = parseRows(res.getBody());
            if (result.rows.isEmpty()) {
                result.message = 'SAP returned no Output Tax data. ' + sapMessage(res.getBody(), '');
                return result;
            }
            // One row per Country + Tax Condition Type (several Sales Areas can return the same one).
            // SAP sends CUSTOMER_CODE empty; it is the customer that was requested (stays blank for a new customer)
            Set<String> keys = new Set<String>();
            List<Row> unique = new List<Row>();
            for (Row row : result.rows) {
                if (String.isBlank(row.customerCode) && String.isNotBlank(customerCode)) {
                    row.customerCode = customerCode;
                }
                if (keys.add(rowKey(row.countryCode, row.conditionType))) {
                    unique.add(row);
                }
            }
            result.rows = unique;
            result.success = true;
        } catch (Exception e) {
            result.message = 'Error while fetching Output Tax from SAP: ' + e.getMessage();
        }
        return result;
    }

    /**
     * Upserts the screen rows as Account-level Output Tax records. A new row matching a saved record
     * (same Country + Tax Condition Type) updates that record instead of creating a duplicate.
     * Rows whose Tax Condition Type is not a value of the picklist are not sent by the screen.
     */
    @AuraEnabled
    public static void saveAccountOutputTax(Id accountId, List<Row> rows) {
        try {
            Account acc = [SELECT Approval_Pending__c FROM Account WHERE Id = :accountId WITH USER_MODE];
            if (acc.Approval_Pending__c == true) {
                throw auraError(APPROVAL_PENDING_MESSAGE);
            }
            Map<String, Id> savedIds = new Map<String, Id>();
            for (Output_Tax__c saved : [
                SELECT Id, Country_Code__c, Tax_Condition_Type_Code__c
                FROM Output_Tax__c
                WHERE Account__c = :accountId AND Sales_Area__c = null
                WITH USER_MODE
            ]) {
                savedIds.put(rowKey(saved.Country_Code__c, saved.Tax_Condition_Type_Code__c), saved.Id);
            }

            List<Output_Tax__c> records = new List<Output_Tax__c>();
            Set<String> seen = new Set<String>();
            for (Row row : rows == null ? new List<Row>() : rows) {
                String key = rowKey(row.countryCode, row.conditionType);
                if (!seen.add(key)) {
                    continue;
                }
                if (String.isBlank(row.classification)) {
                    throw auraError('Select a Tax Classification for ' + row.countryCode + ' / ' + row.conditionType + '.');
                }
                Output_Tax__c tax = new Output_Tax__c(
                    Id = row.id != null ? row.id : savedIds.get(key),
                    Customer_Code__c = fit(row.customerCode, Output_Tax__c.Customer_Code__c),
                    Country_Code__c = fit(row.countryCode, Output_Tax__c.Country_Code__c),
                    Country_Desc__c = fit(row.countryDesc, Output_Tax__c.Country_Desc__c),
                    Tax_Condition_Type_Code__c = row.conditionType,
                    Tax_Condition_Type_Description__c = fit(row.conditionTypeDesc, Output_Tax__c.Tax_Condition_Type_Description__c),
                    Tax_Classification_Code__c = row.classification,
                    Tax_Description__c = fit(row.taxDesc, Output_Tax__c.Tax_Description__c)
                );
                if (tax.Id == null) {
                    tax.Account__c = accountId;
                }
                records.add(tax);
            }
            upsert as user records;
        } catch (Exception e) {
            throw toAuraException(e);
        }
    }

    private static String rowKey(String countryCode, String conditionType) {
        return (countryCode == null ? '' : countryCode.trim().toUpperCase()) + '|'
            + (conditionType == null ? '' : conditionType.trim().toUpperCase());
    }

    // SAP texts can be longer than the Salesforce field
    private static String fit(String value, Schema.SObjectField field) {
        return value == null ? null : value.left(field.getDescribe().getLength());
    }

    // AuraHandledException only keeps getMessage() when setMessage is called too
    private static AuraHandledException auraError(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        return e;
    }

    // First readable DML / validation message (e.g. the approval lock rule) for the screen
    private static AuraHandledException toAuraException(Exception e) {
        if (e instanceof AuraHandledException) {
            return (AuraHandledException) e;
        }
        String message = e instanceof DmlException ? ((DmlException) e).getDmlMessage(0) : e.getMessage();
        AuraHandledException auraEx = new AuraHandledException(message);
        auraEx.setMessage(message);
        return auraEx;
    }

    /**
     * CPI currently returns the SAP RFC response as XML
     * (<ZGBSDFM_SFDC_BP_OUTPUT_TAXResponse><ET_BP_OUTPUT_TAX><item>...</item></ET_BP_OUTPUT_TAX>);
     * JSON is also accepted, with the rows at the top level or inside any wrapper.
     */
    @TestVisible
    private static List<Row> parseRows(String body) {
        List<Row> rows = new List<Row>();
        if (String.isBlank(body)) {
            return rows;
        }
        List<Map<String, Object>> items = isXml(body)
            ? findXmlRows(xmlRoot(body))
            : findRows(JSON.deserializeUntyped(body));
        for (Map<String, Object> item : items) {
            Row row = new Row();
            row.customerCode = value(item, 'customerCode');
            row.countryCode = value(item, 'countryCode');
            row.countryDesc = value(item, 'countryDesc');
            row.conditionType = value(item, 'conditionType');
            row.conditionTypeDesc = value(item, 'conditionTypeDesc');
            row.classification = value(item, 'classification');
            row.taxDesc = value(item, 'taxDesc');
            if (String.isNotBlank(row.conditionType)) {
                rows.add(row);
            }
        }
        return rows;
    }

    private static Boolean isXml(String body) {
        return body.trim().startsWith('<');
    }

    private static Dom.XmlNode xmlRoot(String body) {
        Dom.Document doc = new Dom.Document();
        doc.load(body.trim());
        return doc.getRootElement();
    }

    // An element whose children include a Tax Condition Type is one row; its child elements become the row's keys
    private static List<Map<String, Object>> findXmlRows(Dom.XmlNode node) {
        List<Map<String, Object>> rows = new List<Map<String, Object>>();
        Map<String, Object> values = new Map<String, Object>();
        for (Dom.XmlNode child : node.getChildElements()) {
            values.put(child.getName().toUpperCase(), child.getText());
        }
        if (value(values, 'conditionType') != null) {
            rows.add(values);
            return rows;
        }
        for (Dom.XmlNode child : node.getChildElements()) {
            rows.addAll(findXmlRows(child));
        }
        return rows;
    }

    private static List<Map<String, Object>> findRows(Object node) {
        List<Map<String, Object>> rows = new List<Map<String, Object>>();
        if (node instanceof List<Object>) {
            for (Object child : (List<Object>) node) {
                rows.addAll(findRows(child));
            }
        } else if (node instanceof Map<String, Object>) {
            Map<String, Object> obj = upperKeys((Map<String, Object>) node);
            if (value(obj, 'conditionType') != null) {
                rows.add(obj);
            } else {
                for (Object child : obj.values()) {
                    rows.addAll(findRows(child));
                }
            }
        }
        return rows;
    }

    private static Map<String, Object> upperKeys(Map<String, Object> source) {
        Map<String, Object> result = new Map<String, Object>();
        for (String key : source.keySet()) {
            result.put(key.toUpperCase(), source.get(key));
        }
        return result;
    }

    private static String value(Map<String, Object> item, String column) {
        for (String key : KEYS.get(column)) {
            Object raw = item.get(key);
            if (raw != null && !(raw instanceof Map<String, Object>) && !(raw instanceof List<Object>)) {
                String text = String.valueOf(raw).trim();
                if (text != '') {
                    return text;
                }
            }
        }
        return null;
    }

    // First MESSAGE found in the body (SAP / CPI error format), else the given fallback
    private static String sapMessage(String body, String fallback) {
        if (String.isNotBlank(body) && isXml(body)) {
            Matcher m = Pattern.compile('(?is)<(?:[\\w-]+:)?(?:MESSAGE|faultstring)>([^<]+)<').matcher(body);
            return m.find() ? m.group(1).trim() : fallback;
        }
        try {
            String found = findMessage(JSON.deserializeUntyped(body));
            if (String.isNotBlank(found)) {
                return found;
            }
        } catch (Exception e) {
            if (String.isNotBlank(body)) {
                return body.abbreviate(500);
            }
        }
        return fallback;
    }

    private static String findMessage(Object node) {
        if (node instanceof Map<String, Object>) {
            Map<String, Object> obj = upperKeys((Map<String, Object>) node);
            if (obj.get('MESSAGE') instanceof String) {
                return (String) obj.get('MESSAGE');
            }
            for (Object child : obj.values()) {
                String found = findMessage(child);
                if (found != null) {
                    return found;
                }
            }
        } else if (node instanceof List<Object>) {
            for (Object child : (List<Object>) node) {
                String found = findMessage(child);
                if (found != null) {
                    return found;
                }
            }
        }
        return null;
    }
}