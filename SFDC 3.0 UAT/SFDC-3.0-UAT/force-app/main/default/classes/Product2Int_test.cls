@isTest
public class Product2Int_test {
    // Test setup method to create required data
    @testSetup
    static void setup() {
        // Create FieldsMapping__c data
        List<FieldsMapping__c> mappings = new List<FieldsMapping__c>();
        
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'Unique_Product_SKU__c', SAP_Api_Name__c = 'Material', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'Capacity__c', SAP_Api_Name__c = 'VOLUM', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'CreatedById', SAP_Api_Name__c = 'Created_By', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'Height__c', SAP_Api_Name__c = 'GLASS_CONTR_HEIGHT_MM', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'Diameter__c', SAP_Api_Name__c = 'GLASS_CONTR_WIDTH_DIAMETER_MM', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        //mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'Glass_Colour__c', SAP_Api_Name__c = ''));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'Glass_Type__c', SAP_Api_Name__c = 'GLASS_CODE', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'LastModifiedById', SAP_Api_Name__c = 'Lastmodify_By', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'LoB__c', SAP_Api_Name__c = 'Division', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'Material_Group__c', SAP_Api_Name__c = 'Material_Group', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'Material_Group_1__c', SAP_Api_Name__c = 'Material_Group1', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'Material_Group_2__c', SAP_Api_Name__c = 'Material_Group2', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'Material_Group_3__c', SAP_Api_Name__c = 'Material_Group3', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'Material_Group_4__c', SAP_Api_Name__c = 'Material_Group4', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'Neck_Finish__c', SAP_Api_Name__c = 'Finish', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'OFC__c', SAP_Api_Name__c = 'Practical_Fill_Capacity', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'StockKeepingUnit', SAP_Api_Name__c = 'Material', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'Family', SAP_Api_Name__c = 'Ex_Mat_Grp', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'Name', SAP_Api_Name__c = 'Material_Descr', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'ProductCode', SAP_Api_Name__c = 'Material', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'Product_Type__c', SAP_Api_Name__c = 'Material_Type', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'QuantityUnitOfMeasure', SAP_Api_Name__c = 'UOM', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'Shape__c', SAP_Api_Name__c = 'GLASS_CONTR_BODY_SHAPE', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'Weight__c', SAP_Api_Name__c = 'Gross_Weight', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        mappings.add(new FieldsMapping__c(Salesforce_API_Name__c = 'IsActive', SAP_Api_Name__c = 'ACTIVE', Salesforce_Object__c = 'Product2', isActive__c = TRUE));
        
        insert mappings;
        Pricebook2 pricebooktest = new Pricebook2(Name = 'Standatd Price Book', isActive=true)  ;
          insert pricebooktest;

        // Insert a Product2 record to update
        Product2 product = new Product2(
            Name = 'Test Product',
            ProductCode = 'BulkAPITest1',
            Unique_Product_SKU__c = 'BulkAPITest1', // Assume this is the field being used
            IsActive = True // Default property for creation
        );
        insert product;

        // Insert another product to update later
        Product2 product2 = new Product2(
            Name = 'Test Product 2',
            ProductCode = 'BulkAPI2',
            Unique_Product_SKU__c = 'BulkAPI2',
            IsActive = true // Initially inactive
        );
        insert product2;
    }

    @isTest
    static void test_createProduct2() {
        // Prepare test data as per the provided JSON example
        List<Product2Wrapper> wrappers = new List<Product2Wrapper>();

        // Example JSON object 1
        Product2Wrapper wrapper1 = new Product2Wrapper();
        wrapper1.VOLUM = 50.00;
        wrapper1.UOM = 'EA';
        wrapper1.Practical_Fill_Capacity = 56.000;
        wrapper1.Material_Type = 'ZFIN';
        wrapper1.Material_Group4 = 'PFP';
        wrapper1.Material_Group3 = '84';
        wrapper1.Material_Group2 = null;
        wrapper1.Material_Group1 = 'F3';
        wrapper1.Material_Group = 'PF01';
        wrapper1.Material_Descr = 'TestBulkAPI1';
        wrapper1.Material = 'BulkAPI1';
        wrapper1.Gross_Weight = 246.00;
        wrapper1.GLASS_CONTR_WIDTH_DIAMETER_MM = 58.000;
        wrapper1.GLASS_CONTR_HEIGHT_MM = 72.100;
        wrapper1.GLASS_CONTR_BODY_SHAPE = 'RO';
        wrapper1.GLASS_CODE = '3';
        wrapper1.Finish = null;
        wrapper1.Ex_Mat_Grp = null;
        wrapper1.Division = 'CP';

        // Example JSON object 2
        Product2Wrapper wrapper2 = new Product2Wrapper();
        wrapper2.VOLUM = 50.00;
        wrapper2.UOM = 'EA';
        wrapper2.Practical_Fill_Capacity = 56.000;
        wrapper2.Material_Type = 'ZFIN';
        wrapper2.Material_Group4 = 'PFP';
        wrapper2.Material_Group3 = '84';
        wrapper2.Material_Group2 = null;
        wrapper2.Material_Group1 = 'F3';
        wrapper2.Material_Group = 'PF01';
        wrapper2.Material_Descr = 'TestBulkAPI2';
        wrapper2.Material = 'BulkAPI2';
        wrapper2.Gross_Weight = 246.00;
        wrapper2.GLASS_CONTR_WIDTH_DIAMETER_MM = 58.000;
        wrapper2.GLASS_CONTR_HEIGHT_MM = 72.100;
        wrapper2.GLASS_CONTR_BODY_SHAPE = 'RO';
        wrapper2.GLASS_CODE = '3';
        wrapper2.Finish = null;
        wrapper2.Ex_Mat_Grp = null;
        wrapper2.Division = 'CP';

        // Add wrappers to the list
        wrappers.add(wrapper1);
        wrappers.add(wrapper2);

        // Set the REST request context
        RestRequest req = new RestRequest();
        req.requestBody = Blob.valueOf(JSON.serialize(wrappers));
        RestContext.request = req;

        RestResponse res = new RestResponse();
        RestContext.response = res;

        // Call the method to test
        Test.startTest();
        Product2Int.createProduct2();
        Test.stopTest();

        // Verify the response
        System.assertEquals(201, res.statusCode, 'Expected status code should be 201');
        System.assertNotEquals(null, res.responseBody, 'Response body should not be null');

        // Optionally, you can deserialize the response to verify the created product details
        List<ProductResponseWrapper> responseList = (List<ProductResponseWrapper>) JSON.deserialize(res.responseBody.toString(), List<ProductResponseWrapper>.class);
        System.assertNotEquals(0, responseList.size(), 'Response list should not be empty');
        System.assertEquals('success', responseList[0].status, 'The first product should succeed in creation.');
        //System.assertEquals('BulkAPI1', responseList[0].material, 'The first product material should match');

        // Add more assertions as required based on your actual logic and needs.
    }

    @isTest
    static void test_updateProduct2() {
        // Prepare test data
        // First, fetch the product created in the setup
        Product2 existingProduct = [
            SELECT Id, ProductCode, IsActive 
            FROM Product2 
            WHERE Unique_Product_SKU__c = 'BulkAPITest1' 
            LIMIT 1
        ];

        List<Product2Wrapper> wrappers = new List<Product2Wrapper>();
        Product2Wrapper wrapper = new Product2Wrapper();
        wrapper.Material = 'BulkAPI2'; // This should match the existing product
        //wrapper.ACTIVE = 'X'; // Set to 'X' to activate

        wrappers.add(wrapper);
        
        // Set the REST request context for the update
        RestRequest req = new RestRequest();
        req.requestBody = Blob.valueOf(JSON.serialize(wrappers));
        RestContext.request = req;

        RestResponse res = new RestResponse();
        RestContext.response = res;

        // Call the method to update the product
        Test.startTest();
        Product2Int.updateProduct2();
        Test.stopTest();
        
        // Verify the response
        System.assertEquals(200, res.statusCode, 'Expected status code should be 200');
        
        // Also check if the product's IsActive status was updated
        existingProduct = [
            SELECT Id, ProductCode, IsActive 
            FROM Product2 
            WHERE Id = :existingProduct.Id 
            LIMIT 1
        ];
        System.assertEquals(true, existingProduct.IsActive, 'Product should be active after update');
    }
    
    @isTest
    static void test_createProduct2_emptyRequest() {
        // Test for empty request body
        RestRequest req = new RestRequest();
        req.requestBody = Blob.valueOf('[]'); // Empty JSON array
        RestContext.request = req;

        RestResponse res = new RestResponse();
        RestContext.response = res;

        // Call the method to test
        Test.startTest();
        Product2Int.createProduct2();
        Test.stopTest();

        // Verify the response for empty request
        System.assertEquals(400, res.statusCode, 'Expected status code should be 400 for empty request');
        System.assertEquals('Error: Request body cannot be empty.', res.responseBody.toString(), 'Error message should be present for empty request');
    }

    @isTest
    static void test_updateProduct2_nonExistentProduct() {
        // Prepare test data with a non-existent ProductCode
        List<Product2Wrapper> wrappers = new List<Product2Wrapper>();
        Product2Wrapper wrapper = new Product2Wrapper();
        wrapper.Material = 'NonExistentSKU'; // This SKU does not exist
        
        wrappers.add(wrapper);
        
        // Set the REST request context for the update
        RestRequest req = new RestRequest();
        req.requestBody = Blob.valueOf(JSON.serialize(wrappers));
        RestContext.request = req;

        RestResponse res = new RestResponse();
        RestContext.response = res;

        // Call the method to update the product with a non-existent SKU
        Test.startTest();
        Product2Int.updateProduct2();
        Test.stopTest();
        
        // Verify the response
        System.assertEquals(200, res.statusCode, 'Expected status code should be 200');
        
        // Check if response contains error message about non-existent product
        List<ProductResponseWrapper> responseList = (List<ProductResponseWrapper>) JSON.deserialize(res.responseBody.toString(), List<ProductResponseWrapper>.class);
        System.assertNotEquals(0, responseList.size(), 'Response list should not be empty');
        System.assertEquals('error', responseList[0].status, 'Expected the first product update to return an error.');
        System.assertEquals('Product with ProductCode NonExistentSKU does not exist.', responseList[0].message, 'Error message should indicate non-existent product.');
    }

}