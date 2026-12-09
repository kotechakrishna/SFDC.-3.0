// CustomerMaterialInfoService_Test: Test class for CustomerMaterialInfoService.
// Validates request building per the ZGBSDFM_SFDC_CUST_MAT_INFO XSD and response parsing of
// E_DATA.item (array, single object, empty, wrapped, malformed), plus HTTP/token error handling.
@isTest
public class CustomerMaterialInfoService_Test {

    // Mock CPI JSON for ZGBSDFM_SFDC_CUST_MAT_INFOResponse built from the XSD (two E_DATA.item rows)
    public static final String BODY_TWO_ITEMS =
        '{"E_DATA":{"item":[' +
        '{"KUNNR":"0000100001","VKORG":"1000","VTWEG":"10","MATNR":"000000000000012345","MAKTX":"Glass Bottle 500ml","KDMAT":"CUST-PART-001","POSTX":"Item text one"},' +
        '{"KUNNR":"0000100001","VKORG":"1000","VTWEG":"20","MATNR":"000000000000067890","MAKTX":"Glass Jar 250ml","KDMAT":"CUST-PART-002","POSTX":"Item text two"}' +
        ']}}';

    // Single row: CPI serializes a one-element sequence as an object instead of an array
    public static final String BODY_ONE_ITEM =
        '{"E_DATA":{"item":{"KUNNR":"0000100001","VKORG":"1000","VTWEG":"10","MATNR":"000000000000012345","MAKTX":"Glass Bottle 500ml","KDMAT":"CUST-PART-001","POSTX":"Item text one"}}}';

    // Empty table: item has minOccurs=0
    public static final String BODY_EMPTY = '{"E_DATA":{}}';

    // Configurable callout mock: returns a token for SAP_Token, otherwise the configured status/body
    public class CustomerMaterialInfoMock implements HttpCalloutMock {
        private Integer statusCode;
        private String body;
        public String lastEndpoint;
        public String lastRequestBody;

        public CustomerMaterialInfoMock(Integer statusCode, String body) {
            this.statusCode = statusCode;
            this.body = body;
        }

        public HTTPResponse respond(HTTPRequest req) {
            HTTPResponse response = new HTTPResponse();
            if (req.getEndpoint().contains('Token')) {
                response.setStatusCode(200);
                response.setBody('{"access_token": "test_access_token"}');
            } else {
                lastEndpoint = req.getEndpoint();
                lastRequestBody = req.getBody();
                response.setStatusCode(statusCode);
                response.setBody(body);
            }
            return response;
        }
    }

    // Mock for failed OAuth token retrieval (same pattern as ProductStockSearchController_Test)
    public class MockHttpFailedTokenGenerator implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HTTPResponse response = new HTTPResponse();
            response.setStatusCode(401);
            response.setBody('{"error": "unauthorized"}');
            return response;
        }
    }

    // Request body must contain exactly the I_CUSTOMER element from the XSD
    @isTest
    static void testBuildRequestBody() {
        String body = CustomerMaterialInfoService.buildRequestBody('0000100001');
        Map<String, Object> parsed = (Map<String, Object>) JSON.deserializeUntyped(body);
        Assert.areEqual(1, parsed.size(), 'Request must contain only the I_CUSTOMER element');
        Assert.areEqual('0000100001', parsed.get('I_CUSTOMER'), 'I_CUSTOMER should carry the customer number');
    }

    // Successful callout with two rows: every XSD element is mapped onto the typed Item
    @isTest
    static void testGetCustomerMaterialInfoSuccess() {
        CustomerMaterialInfoMock mock = new CustomerMaterialInfoMock(200, BODY_TWO_ITEMS);
        Test.setMock(HttpCalloutMock.class, mock);

        Test.startTest();
        CustomerMaterialInfoWrapper.Result result = CustomerMaterialInfoService.getCustomerMaterialInfo(' 0000100001 ');
        Test.stopTest();

        Assert.areEqual(200, result.statusCode, 'Status code should be 200');
        Assert.isNull(result.message, 'No error message on success');
        Assert.areEqual('0000100001', result.customerNumber, 'Customer number should be trimmed');
        Assert.areEqual(2, result.items.size(), 'Two E_DATA.item rows expected');
        Assert.isTrue(mock.lastEndpoint.endsWith('CUST_MATINFO'), 'Callout should target the Customer_Material_Info endpoint path');
        Assert.areEqual('{"I_CUSTOMER":"0000100001"}', mock.lastRequestBody, 'Request body must match the XSD request element');
        Assert.areEqual(mock.lastRequestBody, result.payload, 'Payload echoes the request body');

        CustomerMaterialInfoWrapper.Item first = result.items[0];
        Assert.areEqual('0000100001', first.KUNNR, 'KUNNR');
        Assert.areEqual('1000', first.VKORG, 'VKORG');
        Assert.areEqual('10', first.VTWEG, 'VTWEG');
        Assert.areEqual('000000000000012345', first.MATNR, 'MATNR');
        Assert.areEqual('Glass Bottle 500ml', first.MAKTX, 'MAKTX');
        Assert.areEqual('CUST-PART-001', first.KDMAT, 'KDMAT');
        Assert.areEqual('Item text one', first.POSTX, 'POSTX');
        Assert.areEqual('20', result.items[1].VTWEG, 'Second row VTWEG');
    }

    // Single-object item is normalized into a one-element list
    @isTest
    static void testGetCustomerMaterialInfoSingleItem() {
        Test.setMock(HttpCalloutMock.class, new CustomerMaterialInfoMock(200, BODY_ONE_ITEM));

        Test.startTest();
        CustomerMaterialInfoWrapper.Result result = CustomerMaterialInfoService.getCustomerMaterialInfo('0000100001');
        Test.stopTest();

        Assert.areEqual(200, result.statusCode, 'Status code should be 200');
        Assert.areEqual(1, result.items.size(), 'Single item object should yield one row');
        Assert.areEqual('CUST-PART-001', result.items[0].KDMAT, 'KDMAT of the single row');
    }

    // Empty E_DATA returns 200 with no rows and no error
    @isTest
    static void testGetCustomerMaterialInfoEmpty() {
        Test.setMock(HttpCalloutMock.class, new CustomerMaterialInfoMock(200, BODY_EMPTY));

        Test.startTest();
        CustomerMaterialInfoWrapper.Result result = CustomerMaterialInfoService.getCustomerMaterialInfo('0000100001');
        Test.stopTest();

        Assert.areEqual(200, result.statusCode, 'Status code should be 200');
        Assert.isNull(result.message, 'No error message for an empty result');
        Assert.areEqual(0, result.items.size(), 'Empty E_DATA should yield no rows');
    }

    // Non-200 HTTP response is surfaced with the SAP/CPI body as the message
    @isTest
    static void testGetCustomerMaterialInfoHttpError() {
        Test.setMock(HttpCalloutMock.class, new CustomerMaterialInfoMock(500, '{"error":"RFC failure"}'));

        Test.startTest();
        CustomerMaterialInfoWrapper.Result result = CustomerMaterialInfoService.getCustomerMaterialInfo('0000100001');
        Test.stopTest();

        Assert.areEqual(500, result.statusCode, 'Status code should be propagated');
        Assert.isTrue(result.message.contains('RFC failure'), 'Error body should be surfaced as the message');
        Assert.areEqual(0, result.items.size(), 'No rows on error');
    }

    // Non-200 with an empty body falls back to a generic message
    @isTest
    static void testGetCustomerMaterialInfoHttpErrorBlankBody() {
        Test.setMock(HttpCalloutMock.class, new CustomerMaterialInfoMock(503, ''));

        Test.startTest();
        CustomerMaterialInfoWrapper.Result result = CustomerMaterialInfoService.getCustomerMaterialInfo('0000100001');
        Test.stopTest();

        Assert.areEqual(503, result.statusCode, 'Status code should be propagated');
        Assert.areEqual('Failed to fetch customer material info.', result.message, 'Generic message when body is blank');
    }

    // 200 with a malformed body is reported as a 500 parse error, never thrown to the UI
    @isTest
    static void testGetCustomerMaterialInfoMalformedBody() {
        Test.setMock(HttpCalloutMock.class, new CustomerMaterialInfoMock(200, 'not-json'));

        Test.startTest();
        CustomerMaterialInfoWrapper.Result result = CustomerMaterialInfoService.getCustomerMaterialInfo('0000100001');
        Test.stopTest();

        Assert.areEqual(500, result.statusCode, 'Parse failure should be reported as 500');
        Assert.isTrue(result.message.contains('Failed to parse'), 'Parse error message expected');
        Assert.areEqual(0, result.items.size(), 'No rows on parse failure');
    }

    // Failed OAuth token retrieval yields 401 via HttpUtil
    @isTest
    static void testGetCustomerMaterialInfoTokenFailure() {
        Test.setMock(HttpCalloutMock.class, new MockHttpFailedTokenGenerator());

        Test.startTest();
        CustomerMaterialInfoWrapper.Result result = CustomerMaterialInfoService.getCustomerMaterialInfo('0000100001');
        Test.stopTest();

        Assert.areEqual(401, result.statusCode, 'Status code should be 401 for failed token retrieval');
        Assert.isTrue(result.message.contains('access to SAP'), 'Token error message expected');
    }

    // Blank or null customer numbers are rejected before any callout
    @isTest
    static void testGetCustomerMaterialInfoBlankCustomer() {
        Test.startTest();
        CustomerMaterialInfoWrapper.Result blank = CustomerMaterialInfoService.getCustomerMaterialInfo('   ');
        CustomerMaterialInfoWrapper.Result nul = CustomerMaterialInfoService.getCustomerMaterialInfo(null);
        Test.stopTest();

        Assert.areEqual(400, blank.statusCode, 'Blank customer number should return 400');
        Assert.areEqual(400, nul.statusCode, 'Null customer number should return 400');
        Assert.isTrue(blank.message.contains('Customer number is required'), 'Validation message expected');
    }

    // parseResponse edge cases: wrapped response element, flattened E_DATA array, null item,
    // non-object rows, blank body, non-object root, missing elements
    @isTest
    static void testParseResponseVariants() {
        List<CustomerMaterialInfoWrapper.Item> wrapped = CustomerMaterialInfoService.parseResponse(
            '{"ZGBSDFM_SFDC_CUST_MAT_INFOResponse":' + BODY_ONE_ITEM + '}');
        Assert.areEqual(1, wrapped.size(), 'Response element wrapper should be unwrapped');

        List<CustomerMaterialInfoWrapper.Item> flattened = CustomerMaterialInfoService.parseResponse(
            '{"E_DATA":[{"KUNNR":"0000100001","MATNR":"1"},{"KUNNR":"0000100001","MATNR":"2"}]}');
        Assert.areEqual(2, flattened.size(), 'Flattened E_DATA array should be accepted');
        Assert.areEqual('', flattened[0].VKORG, 'Missing elements default to empty string');

        Assert.areEqual(0, CustomerMaterialInfoService.parseResponse('{"E_DATA":{"item":null}}').size(), 'Null item yields no rows');
        Assert.areEqual(0, CustomerMaterialInfoService.parseResponse('{"E_DATA":{"item":["x", 1]}}').size(), 'Non-object rows are skipped');
        Assert.areEqual(0, CustomerMaterialInfoService.parseResponse('{"E_DATA":"x"}').size(), 'Scalar E_DATA yields no rows');
        Assert.areEqual(0, CustomerMaterialInfoService.parseResponse('{}').size(), 'Missing E_DATA yields no rows');
        Assert.areEqual(0, CustomerMaterialInfoService.parseResponse('').size(), 'Blank body yields no rows');
        Assert.areEqual(0, CustomerMaterialInfoService.parseResponse(null).size(), 'Null body yields no rows');

        Assert.areEqual(0, CustomerMaterialInfoService.parseResponse('[1,2,3]').size(), 'Array of non-object rows yields no rows');

        Boolean threw = false;
        try {
            CustomerMaterialInfoService.parseResponse('123');
        } catch (JSONException e) {
            threw = true;
            Assert.isTrue(e.getMessage().contains('123'), 'Error should quote the start of the body');
        }
        Assert.isTrue(threw, 'Scalar root must throw JSONException');
    }

    // Empty SOAP reply from SAP (<E_DATA/>): 200 with no rows and no error, so the LWC shows "no results"
    public static final String SOAP_EMPTY =
        '<soap-env:Envelope xmlns:soap-env="http://schemas.xmlsoap.org/soap/envelope/"><soap-env:Header/><soap-env:Body>' +
        '<n0:ZGBSDFM_SFDC_CUST_MAT_INFOResponse xmlns:n0="urn:sap-com:document:sap:rfc:functions"><E_DATA/>' +
        '</n0:ZGBSDFM_SFDC_CUST_MAT_INFOResponse></soap-env:Body></soap-env:Envelope>';

    @isTest
    static void testGetCustomerMaterialInfoEmptySoap() {
        Test.setMock(HttpCalloutMock.class, new CustomerMaterialInfoMock(200, SOAP_EMPTY));

        Test.startTest();
        CustomerMaterialInfoWrapper.Result result = CustomerMaterialInfoService.getCustomerMaterialInfo('0000100001');
        Test.stopTest();

        Assert.areEqual(200, result.statusCode, 'Empty SOAP reply is not an error');
        Assert.isNull(result.message, 'No error message for an empty SOAP reply');
        Assert.areEqual(0, result.items.size(), '<E_DATA/> should yield no rows');
    }

    // JSON null body (CPI conversion of an empty reply) is "no data", not a parse error
    @isTest
    static void testGetCustomerMaterialInfoJsonNull() {
        Test.setMock(HttpCalloutMock.class, new CustomerMaterialInfoMock(200, 'null'));

        Test.startTest();
        CustomerMaterialInfoWrapper.Result result = CustomerMaterialInfoService.getCustomerMaterialInfo('0000100001');
        Test.stopTest();

        Assert.areEqual(200, result.statusCode, 'JSON null is not an error');
        Assert.isNull(result.message, 'No error message for JSON null');
        Assert.areEqual(0, result.items.size(), 'JSON null should yield no rows');
    }

    // XML replies: rows under E_DATA/item, empty E_DATA wrapped in a JSON string, SOAP fault, malformed XML
    @isTest
    static void testParseResponseXml() {
        String soapTwoItems =
            '<soap-env:Envelope xmlns:soap-env="http://schemas.xmlsoap.org/soap/envelope/"><soap-env:Body>' +
            '<n0:ZGBSDFM_SFDC_CUST_MAT_INFOResponse xmlns:n0="urn:sap-com:document:sap:rfc:functions"><E_DATA>' +
            '<item><KUNNR>0000100001</KUNNR><VKORG>1000</VKORG><VTWEG>10</VTWEG><MATNR>000000000000012345</MATNR>' +
            '<MAKTX>Glass Bottle 500ml</MAKTX><KDMAT>CUST-PART-001</KDMAT><POSTX>Item text one</POSTX></item>' +
            '<item><KUNNR>0000100001</KUNNR><MATNR>000000000000067890</MATNR><KDMAT>CUST-PART-002</KDMAT></item>' +
            '</E_DATA></n0:ZGBSDFM_SFDC_CUST_MAT_INFOResponse></soap-env:Body></soap-env:Envelope>';

        List<CustomerMaterialInfoWrapper.Item> rows = CustomerMaterialInfoService.parseResponse(soapTwoItems);
        Assert.areEqual(2, rows.size(), 'Two E_DATA/item rows expected');
        Assert.areEqual('1000', rows[0].VKORG, 'VKORG from XML');
        Assert.areEqual('Item text one', rows[0].POSTX, 'POSTX from XML');
        Assert.areEqual('CUST-PART-002', rows[1].KDMAT, 'KDMAT of second XML row');
        Assert.areEqual('', rows[1].VKORG, 'Missing XML element defaults to empty string');

        Assert.areEqual(0, CustomerMaterialInfoService.parseResponse(SOAP_EMPTY).size(), 'Empty <E_DATA/> yields no rows');
        Assert.areEqual(0, CustomerMaterialInfoService.parseResponse(JSON.serialize(SOAP_EMPTY)).size(),
            'SOAP XML wrapped in a JSON string is parsed');

        Boolean faultThrown = false;
        try {
            CustomerMaterialInfoService.parseResponse(
                '<soap-env:Envelope xmlns:soap-env="http://schemas.xmlsoap.org/soap/envelope/"><soap-env:Body>' +
                '<soap-env:Fault><faultcode>soap-env:Server</faultcode><faultstring>RFC error</faultstring></soap-env:Fault>' +
                '</soap-env:Body></soap-env:Envelope>');
        } catch (JSONException e) {
            faultThrown = true;
            Assert.isTrue(e.getMessage().contains('RFC error'), 'Fault string should be surfaced');
        }
        Assert.isTrue(faultThrown, 'SOAP fault must throw');

        Test.setMock(HttpCalloutMock.class, new CustomerMaterialInfoMock(200, '<E_DATA><item>'));
        Test.startTest();
        CustomerMaterialInfoWrapper.Result result = CustomerMaterialInfoService.getCustomerMaterialInfo('0000100001');
        Test.stopTest();
        Assert.areEqual(500, result.statusCode, 'Malformed XML is reported as a parse error');
        Assert.isTrue(result.message.contains('Failed to parse'), 'Parse error message expected');
    }

    // JSON variants: top-level array, double-encoded JSON, namespace-prefixed wrapper, MATERIAL_DETAILS with CPI names
    @isTest
    static void testParseResponseJsonVariants() {
        List<CustomerMaterialInfoWrapper.Item> arrayRoot = CustomerMaterialInfoService.parseResponse(
            '[{"KUNNR":"0000100001","MATNR":"1"},{"KUNNR":"0000100001","MATNR":"2"}]');
        Assert.areEqual(2, arrayRoot.size(), 'Top-level array of rows should be accepted');
        Assert.areEqual('2', arrayRoot[1].MATNR, 'MATNR of second array row');

        Assert.areEqual(1, CustomerMaterialInfoService.parseResponse(JSON.serialize(BODY_ONE_ITEM)).size(),
            'Double-encoded JSON should be parsed');
        Assert.areEqual(0, CustomerMaterialInfoService.parseResponse('""').size(), 'Empty JSON string yields no rows');

        Assert.areEqual(1, CustomerMaterialInfoService.parseResponse(
            '{"n0:ZGBSDFM_SFDC_CUST_MAT_INFOResponse":' + BODY_ONE_ITEM + '}').size(),
            'Namespace-prefixed response wrapper should be unwrapped');
        Assert.areEqual(0, CustomerMaterialInfoService.parseResponse('{"E_DATA":""}').size(),
            'E_DATA converted from an empty element yields no rows');

        List<CustomerMaterialInfoWrapper.Item> cpi = CustomerMaterialInfoService.parseResponse(
            '{"MATERIAL_DETAILS":[{"CUSTOMER_NUMBER":"0000100001","SALES_ORGANIZATION":"1000","DISTRIBUTION_CHANNEL":"10",' +
            '"MATERIAL_NUMBER":"12345","MATERIAL_DESCRIPTION":"Bottle","CUSTOMER_MATERIAL_NUMBER":"CP-1",' +
            '"CUSTOMER_MATERIAL_DESCRIPTION":"Text"}]}');
        Assert.areEqual(1, cpi.size(), 'MATERIAL_DETAILS rows should be parsed');
        Assert.areEqual('0000100001', cpi[0].KUNNR, 'CUSTOMER_NUMBER maps to KUNNR');
        Assert.areEqual('CP-1', cpi[0].KDMAT, 'CUSTOMER_MATERIAL_NUMBER maps to KDMAT');
        Assert.areEqual('Text', cpi[0].POSTX, 'CUSTOMER_MATERIAL_DESCRIPTION maps to POSTX');
    }
}