@isTest
public class RedirectControllerTest {

    @isTest
    static void testOpenLink() {
        // Arrange
        RedirectController controller = new RedirectController();

        // Act
        PageReference result = controller.openlink();

        // Assert
        System.assertNotEquals(null, result, 'The PageReference result should not be null.');
        System.assertEquals('https://www.amazon.com', result.getUrl(), 'The URL should match the expected value.');
        System.assertEquals(false, result.getRedirect(), 'The redirect flag should be set to false.');
    }
}