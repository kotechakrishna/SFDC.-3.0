@isTest
public class ProductResponseWrapperTest {

    @isTest
    static void testProductResponseWrapperFullConstructor() {
        // Arrange
        String expectedStatus = 'success';
        String expectedMessage = 'Product created successfully.';
        String expectedProductId = '01t0K0000046H1yQAC'; // example Product2 Id
        String expectedProductCode = 'PROD1234';

        // Act
        ProductResponseWrapper response = new ProductResponseWrapper(expectedStatus, expectedMessage, expectedProductId, expectedProductCode);
        
        // Assert
        System.assertEquals(expectedStatus, response.status, 'The status should be correctly set to success.');
        System.assertEquals(expectedMessage, response.message, 'The message should be correctly set.');
        System.assertEquals(expectedProductId, response.productId, 'The productId should be correctly set.');
        System.assertEquals(expectedProductCode, response.productCode, 'The productCode should be correctly set.');
    }

    @isTest
    static void testProductResponseWrapperThreeParameterConstructor() {
        // Arrange
        String expectedStatus = 'error';
        String expectedMessage = 'Product creation failed.';
        String expectedProductId = '01t0K0000046H1yQAC'; // example Product2 Id

        // Act
        ProductResponseWrapper response = new ProductResponseWrapper(expectedStatus, expectedMessage, expectedProductId);
        
        // Assert
        System.assertEquals(expectedStatus, response.status, 'The status should be correctly set to error.');
        System.assertEquals(expectedMessage, response.message, 'The message should be correctly set.');
        System.assertEquals(expectedProductId, response.productId, 'The productId should be correctly set.');
        System.assertEquals(null, response.productCode, 'The productCode should be null when not set.');
    }

    @isTest
    static void testProductResponseWrapperNullValues() {
        // Arrange
        String expectedStatus = 'success';
        String expectedMessage = 'All fields are null.';
        String expectedProductId = null; // No productId
        String expectedProductCode = null; // No product code

        // Act
        ProductResponseWrapper response = new ProductResponseWrapper(expectedStatus, expectedMessage, expectedProductId, expectedProductCode);
        
        // Assert
        System.assertEquals(expectedStatus, response.status, 'The status should be correctly set to success.');
        System.assertEquals(expectedMessage, response.message, 'The message should be correctly set.');
        System.assertEquals(expectedProductId, response.productId, 'The productId should be null when not set.');
        System.assertEquals(expectedProductCode, response.productCode, 'The productCode should be null when not set.');
    }

    @isTest
    static void testProductResponseWrapperHandlingInvalidData() {
        // Arrange
        String expectedStatus = 'error';
        String expectedMessage = 'Product ID is invalid.';
        String expectedProductId = '01t0K0000046INVALID'; // an assumed invalid Product2 Id

        // Act
        ProductResponseWrapper response = new ProductResponseWrapper(expectedStatus, expectedMessage, expectedProductId);
        
        // Assert
        System.assertEquals(expectedStatus, response.status, 'The status should indicate error.');
        System.assertEquals(expectedMessage, response.message, 'The message should be correctly set.');
        System.assertEquals(expectedProductId, response.productId, 'The productId should be correctly set.');
        System.assertEquals(null, response.productCode, 'The productCode should be null since it was not set in this constructor.');
    }
}