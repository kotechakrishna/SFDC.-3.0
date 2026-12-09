@isTest
public class ProductStockSearchController_Test {
    
    public class MockHttpResponseGenerator implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HTTPResponse response = new HTTPResponse();
            if (req.getEndpoint().contains('Token')) {
                response.setStatusCode(200);
                response.setBody('{"access_token": "test_access_token"}');
            } else {
                response.setStatusCode(200);
                response.setBody('{"MAT001": [{"PlantCode": "1110", "UnrestrictedStock": 100}, {"PlantCode": "1120", "UnrestrictedStock": 50}]}');
            }
            return response;
        }
    }
    
    public class MockHttpFailedTokenGenerator implements HttpCalloutMock {
        public HTTPResponse respond(HTTPRequest req) {
            HTTPResponse response = new HTTPResponse();
            response.setStatusCode(401);
            response.setBody('{"error": "unauthorized"}');
            return response;
        }
    }
    
    @TestSetup
    static void setupTestData() {
        Product2 testProduct = new Product2(
            Name = 'Test Product',
            ProductCode = 'MAT001',
            IsActive = true
        );
        insert testProduct;
        
        Product2 testProduct2 = new Product2(
            Name = 'Test Product 2',
            ProductCode = 'MAT002',
            IsActive = true
        );
        insert testProduct2;
        
        Product2 inactiveProduct = new Product2(
            Name = 'Inactive Product',
            ProductCode = 'MAT003',
            IsActive = false
        );
        insert inactiveProduct;
    }
    
    @isTest
    static void testGetProductStock() {
        Product2 prod = [SELECT Id FROM Product2 WHERE ProductCode = 'MAT001' LIMIT 1];
        
        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());
        
        Test.startTest();
        SAPResponseWrapper result = ProductStockSearchController.getProductStock(prod.Id);
        Test.stopTest();
        
        System.assertEquals(200, result.statusCode, 'Status code should be 200');
        System.assert(result.responseBody.contains('MAT001'), 'Response should contain product code');
    }
    
    @isTest
    static void testGetProductStockNullId() {
        Test.startTest();
        SAPResponseWrapper result = ProductStockSearchController.getProductStock(null);
        Test.stopTest();
        
        System.assertEquals(400, result.statusCode, 'Status code should be 400 for null ID');
    }
    
    @isTest
    static void testGetMultiProductStock() {
        List<String> productCodes = new List<String>{ 'MAT001', 'MAT002' };
        
        Test.setMock(HttpCalloutMock.class, new MockHttpResponseGenerator());
        
        Test.startTest();
        SAPResponseWrapper result = ProductStockSearchController.getMultiProductStock(productCodes);
        Test.stopTest();
        
        System.assertEquals(200, result.statusCode, 'Status code should be 200');
        System.assertNotEquals(null, result.payload, 'Payload should not be null');
    }
    
    @isTest
    static void testGetMultiProductStockEmpty() {
        Test.startTest();
        SAPResponseWrapper result = ProductStockSearchController.getMultiProductStock(new List<String>());
        Test.stopTest();
        
        System.assertEquals(400, result.statusCode, 'Status code should be 400 for empty list');
    }
    
    @isTest
    static void testGetMultiProductStockNull() {
        Test.startTest();
        SAPResponseWrapper result = ProductStockSearchController.getMultiProductStock(null);
        Test.stopTest();
        
        System.assertEquals(400, result.statusCode, 'Status code should be 400 for null list');
    }
    
    @isTest
    static void testGetMultiProductStockTokenFailure() {
        List<String> productCodes = new List<String>{ 'MAT001' };
        
        Test.setMock(HttpCalloutMock.class, new MockHttpFailedTokenGenerator());
        
        Test.startTest();
        SAPResponseWrapper result = ProductStockSearchController.getMultiProductStock(productCodes);
        Test.stopTest();
        
        System.assertEquals(401, result.statusCode, 'Status code should be 401 for failed token');
    }
    
    @isTest
    static void testGetPlantMapping() {
        Test.startTest();
        Map<String, String> plantMap = ProductStockSearchController.getPlantMapping();
        Test.stopTest();
        
        System.assertNotEquals(null, plantMap, 'Plant map should not be null');
        System.assert(!plantMap.isEmpty(), 'Plant map should not be empty');
        System.assert(plantMap.containsKey('1110'), 'Plant map should contain plant code 1110');
    }
    
    @isTest
    static void testGetActiveProducts() {
        Test.startTest();
        List<Map<String, String>> products = ProductStockSearchController.getActiveProducts('Test');
        Test.stopTest();
        
        System.assertEquals(2, products.size(), 'Should return 2 active products matching search');
    }
    
    @isTest
    static void testGetActiveProductsNull() {
        Test.startTest();
        List<Map<String, String>> products = ProductStockSearchController.getActiveProducts(null);
        Test.stopTest();
        
        System.assert(!products.isEmpty(), 'Should return active products');
    }
    
    @isTest
    static void testGetActiveProductsNoMatch() {
        Test.startTest();
        List<Map<String, String>> products = ProductStockSearchController.getActiveProducts('ZZZZNONEXISTENT');
        Test.stopTest();
        
        System.assertEquals(0, products.size(), 'Should return no products for non-matching search');
    }
}