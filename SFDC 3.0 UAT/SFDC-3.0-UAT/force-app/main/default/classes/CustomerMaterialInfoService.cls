// CustomerMaterialInfoService: Service layer for the SAP Customer Material Info CPI endpoint.
// Builds the request per the ZGBSDFM_SFDC_CUST_MAT_INFO XSD, sends it via HttpUtil
// (Named Credential SAP_Endpoint + API_Endpoint__mdt path) and parses E_DATA.item rows
// into CustomerMaterialInfoWrapper.Item records. Clone of the ProductStockSearchController callout logic.
public with sharing class CustomerMaterialInfoService {

    // Endpoint developer name in API_Endpoint__mdt for the Customer Material Info CPI endpoint
    @TestVisible
    private static final String ENDPOINT_DEV_NAME = 'Customer_Material_Info';

    // JSON keys from the XSD
    private static final String KEY_RESPONSE = 'ZGBSDFM_SFDC_CUST_MAT_INFOResponse';
    private static final String KEY_E_DATA = 'E_DATA';
    private static final String KEY_ITEM = 'item';
    // Row container used by the current CPI JSON format
    private static final String KEY_MATERIAL_DETAILS = 'MATERIAL_DETAILS';
    // Max characters of the raw body quoted in an unexpected-format error
    private static final Integer BODY_SNIPPET_LENGTH = 200;

    // Sends the customer number to SAP and returns the typed result.
    // Never throws: callout, HTTP and parse failures are reported through statusCode / message.
    public static CustomerMaterialInfoWrapper.Result getCustomerMaterialInfo(String customerNumber) {
        CustomerMaterialInfoWrapper.Result result = new CustomerMaterialInfoWrapper.Result();
        result.customerNumber = customerNumber == null ? null : customerNumber.trim();

        if (String.isBlank(result.customerNumber)) {
            result.statusCode = 400;
            result.message = 'Error: Customer number is required.';
            result.responseBody = result.message;
            return result;
        }

        String requestBody = buildRequestBody(result.customerNumber);
        SAPResponseWrapper response = HttpUtil.sendPostRequest(ENDPOINT_DEV_NAME, requestBody);
        System.debug('CustomerMaterialInfo Request Body: ' + requestBody);
        System.debug('CustomerMaterialInfo Response Status: ' + response.statusCode);
        System.debug('CustomerMaterialInfo Response Body: ' + response.responseBody);

        result.statusCode = response.statusCode;
        result.responseBody = response.responseBody;
        result.payload = response.payload;

        if (response.statusCode != 200) {
            result.message = String.isNotBlank(response.message)
                ? response.message
                : 'Failed to fetch customer material info.';
            return result;
        }

        try {
            result.items = parseResponse(response.responseBody);
            result.message = null;
        } catch (Exception e) {
            result.items = new List<CustomerMaterialInfoWrapper.Item>();
            result.statusCode = 500;
            result.message = 'Error: Failed to parse customer material info response. ' + e.getMessage();
        }
        return result;
    }

    // Builds the JSON request body for xsd:element ZGBSDFM_SFDC_CUST_MAT_INFO: {"I_CUSTOMER":"<customer>"}
    public static String buildRequestBody(String customerNumber) {
        CustomerMaterialInfoWrapper.MaterialInfoRequest req = new CustomerMaterialInfoWrapper.MaterialInfoRequest();
        req.I_CUSTOMER = customerNumber;
        return JSON.serialize(req);
    }

    // Parses the CPI reply into typed rows. Accepted shapes:
    //  - JSON object: {"MATERIAL_DETAILS": rows}, {"E_DATA": {"item": rows}} or {"E_DATA": rows},
    //    optionally wrapped in ZGBSDFM_SFDC_CUST_MAT_INFOResponse (with or without a namespace prefix)
    //  - JSON array of rows
    //  - SOAP/XML (raw, or wrapped in a JSON string) with E_DATA/item rows
    // "No data" (blank body, JSON null, empty string, empty E_DATA such as <E_DATA/>) yields an empty list.
    // Malformed or unrecognised bodies throw; the message quotes the start of the body.
    public static List<CustomerMaterialInfoWrapper.Item> parseResponse(String responseBody) {
        if (String.isBlank(responseBody)) {
            return new List<CustomerMaterialInfoWrapper.Item>();
        }

        String body = responseBody.trim();
        if (body.startsWith('<')) {
            return parseXml(body);
        }

        Object parsed = JSON.deserializeUntyped(body);

        // CPI can return the payload as a JSON string (double-encoded JSON or the raw SOAP XML)
        if (parsed instanceof String) {
            String innerBody = ((String) parsed).trim();
            if (String.isBlank(innerBody)) {
                return new List<CustomerMaterialInfoWrapper.Item>();
            }
            if (innerBody.startsWith('<')) {
                return parseXml(innerBody);
            }
            parsed = JSON.deserializeUntyped(innerBody);
        }

        return parseJson(parsed, body);
    }

    // Maps an already-deserialized JSON root to rows.
    private static List<CustomerMaterialInfoWrapper.Item> parseJson(Object parsed, String body) {
        if (parsed == null) {
            return new List<CustomerMaterialInfoWrapper.Item>();
        }
        if (parsed instanceof List<Object>) {
            return toItems(parsed);
        }
        if (!(parsed instanceof Map<String, Object>)) {
            throw new JSONException('Unexpected response format: ' + snippet(body));
        }

        Map<String, Object> root = unwrapResponseElement((Map<String, Object>) parsed);

        if (root.containsKey(KEY_MATERIAL_DETAILS)) {
            return toItems(root.get(KEY_MATERIAL_DETAILS));
        }

        Object eData = root.get(KEY_E_DATA);
        if (eData instanceof Map<String, Object>) {
            return toItems(((Map<String, Object>) eData).get(KEY_ITEM));
        }
        if (eData instanceof List<Object>) {
            // E_DATA already flattened to an array of rows
            return toItems(eData);
        }
        // Missing, null or scalar E_DATA ("" for an empty <E_DATA/>) means no rows
        return new List<CustomerMaterialInfoWrapper.Item>();
    }

    // Unwraps the RFC response element if present; matches "ZGBSDFM_SFDC_CUST_MAT_INFOResponse"
    // and namespace-prefixed variants such as "n0:ZGBSDFM_SFDC_CUST_MAT_INFOResponse".
    private static Map<String, Object> unwrapResponseElement(Map<String, Object> root) {
        for (String key : root.keySet()) {
            if ((key == KEY_RESPONSE || key.endsWith(':' + KEY_RESPONSE))
                    && root.get(key) instanceof Map<String, Object>) {
                return (Map<String, Object>) root.get(key);
            }
        }
        return root;
    }

    // Normalizes a single row object or an array of rows into typed Items; non-object rows are skipped.
    private static List<CustomerMaterialInfoWrapper.Item> toItems(Object rawItems) {
        List<CustomerMaterialInfoWrapper.Item> items = new List<CustomerMaterialInfoWrapper.Item>();
        if (rawItems == null) {
            return items;
        }
        List<Object> rows = rawItems instanceof List<Object>
            ? (List<Object>) rawItems
            : new List<Object>{ rawItems };
        for (Object row : rows) {
            if (row instanceof Map<String, Object>) {
                items.add(toItem((Map<String, Object>) row));
            }
        }
        return items;
    }

    // Parses a SOAP/XML reply: rows are E_DATA/item (or MATERIAL_DETAILS) elements whose leaf
    // children carry the field values. An empty <E_DATA/> yields no rows; a SOAP Fault throws.
    private static List<CustomerMaterialInfoWrapper.Item> parseXml(String xml) {
        Dom.Document doc = new Dom.Document();
        doc.load(xml);

        List<Dom.XmlNode> containers = new List<Dom.XmlNode>();
        Dom.XmlNode fault = collectXml(doc.getRootElement(), containers);
        if (fault != null && containers.isEmpty()) {
            Dom.XmlNode faultString = findXmlChild(fault, 'faultstring');
            throw new JSONException('SAP returned a SOAP fault: '
                + (faultString != null ? faultString.getText() : snippet(xml)));
        }

        List<Object> rows = new List<Object>();
        for (Dom.XmlNode container : containers) {
            Boolean hasItems = false;
            for (Dom.XmlNode child : container.getChildElements()) {
                if (child.getName() == KEY_ITEM) {
                    hasItems = true;
                    rows.add(xmlRow(child));
                }
            }
            // A container without <item> children but with field elements is itself a row
            if (!hasItems && !container.getChildElements().isEmpty()) {
                rows.add(xmlRow(container));
            }
        }
        return toItems(rows);
    }

    // Depth-first walk collecting E_DATA / MATERIAL_DETAILS elements; returns a SOAP Fault element if found.
    private static Dom.XmlNode collectXml(Dom.XmlNode node, List<Dom.XmlNode> containers) {
        String name = node.getName();
        if (name == KEY_E_DATA || name == KEY_MATERIAL_DETAILS) {
            containers.add(node);
            return null;
        }
        Dom.XmlNode fault = name == 'Fault' ? node : null;
        for (Dom.XmlNode child : node.getChildElements()) {
            Dom.XmlNode childFault = collectXml(child, containers);
            if (fault == null) {
                fault = childFault;
            }
        }
        return fault;
    }

    // Returns the first direct child element with the given local name, or null.
    private static Dom.XmlNode findXmlChild(Dom.XmlNode node, String name) {
        for (Dom.XmlNode child : node.getChildElements()) {
            if (child.getName() == name) {
                return child;
            }
        }
        return null;
    }

    // Converts the leaf child elements of an XML row into the same map shape as a JSON row.
    private static Map<String, Object> xmlRow(Dom.XmlNode rowNode) {
        Map<String, Object> row = new Map<String, Object>();
        for (Dom.XmlNode field : rowNode.getChildElements()) {
            row.put(field.getName(), field.getText());
        }
        return row;
    }

    // Maps one row to the typed Item. Accepts the XSD element names (KUNNR, ...) and the
    // descriptive names used by the current CPI format (CUSTOMER_NUMBER, ...).
    private static CustomerMaterialInfoWrapper.Item toItem(Map<String, Object> row) {
        CustomerMaterialInfoWrapper.Item item = new CustomerMaterialInfoWrapper.Item();
        item.KUNNR = pick(row, 'KUNNR', 'CUSTOMER_NUMBER');
        item.VKORG = pick(row, 'VKORG', 'SALES_ORGANIZATION');
        item.VTWEG = pick(row, 'VTWEG', 'DISTRIBUTION_CHANNEL');
        item.MATNR = pick(row, 'MATNR', 'MATERIAL_NUMBER');
        item.MAKTX = pick(row, 'MAKTX', 'MATERIAL_DESCRIPTION');
        item.KDMAT = pick(row, 'KDMAT', 'CUSTOMER_MATERIAL_NUMBER');
        item.POSTX = pick(row, 'POSTX', 'CUSTOMER_MATERIAL_DESCRIPTION');
        return item;
    }

    // Value of the XSD key if present, otherwise of the alternate CPI key, as a trimmed String.
    private static String pick(Map<String, Object> row, String xsdKey, String cpiKey) {
        return asString(row.containsKey(xsdKey) ? row.get(xsdKey) : row.get(cpiKey));
    }

    // Null-safe conversion of a JSON scalar to a trimmed String; '' when the element is absent.
    private static String asString(Object value) {
        return value == null ? '' : String.valueOf(value).trim();
    }

    // First characters of the body for error messages.
    private static String snippet(String body) {
        return body == null ? '' : body.abbreviate(BODY_SNIPPET_LENGTH);
    }
}