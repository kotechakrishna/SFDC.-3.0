@isTest
public class EmailExtractorTest {

    @isTest
    static void testExtractEmails_singleEmail() {
        // Test case with a single email address
        EmailExtractor.Request request = new EmailExtractor.Request();
        request.inputString = 'Contact me at john.doe@example.com for details.';
        
        List<EmailExtractor.Request> requests = new List<EmailExtractor.Request>{request};
        
        List<EmailExtractor.Response> responses = EmailExtractor.extractEmails(requests);

        // Assert that the response contains exactly one email
        System.assertEquals(1, responses[0].emails.size());
        System.assertEquals('john.doe@example.com', responses[0].emails[0]);
    }

    @isTest
    static void testExtractEmails_multipleEmails() {
        // Test case with multiple email addresses
        EmailExtractor.Request request = new EmailExtractor.Request();
        request.inputString = 'Please contact support at jane.doe@example.com or john.smith@company.org.';
        
        List<EmailExtractor.Request> requests = new List<EmailExtractor.Request>{request};
        
        List<EmailExtractor.Response> responses = EmailExtractor.extractEmails(requests);

        // Assert that the response contains exactly two emails
        System.assertEquals(2, responses[0].emails.size());
        System.assertEquals('jane.doe@example.com', responses[0].emails[0]);
        System.assertEquals('john.smith@company.org', responses[0].emails[1]);
    }

    @isTest
    static void testExtractEmails_noEmails() {
        // Test case with no email addresses
        EmailExtractor.Request request = new EmailExtractor.Request();
        request.inputString = 'This string contains no email addresses.';
        
        List<EmailExtractor.Request> requests = new List<EmailExtractor.Request>{request};
        
        List<EmailExtractor.Response> responses = EmailExtractor.extractEmails(requests);

        // Assert that the response contains no emails
        System.assertEquals(0, responses[0].emails.size());
    }

    @isTest
    static void testExtractEmails_malformedEmails() {
        // Test case with malformed email addresses
        EmailExtractor.Request request = new EmailExtractor.Request();
        request.inputString = 'Invalid emails like johndoeatexampledotcom should not be extracted.';
        
        List<EmailExtractor.Request> requests = new List<EmailExtractor.Request>{request};
        
        List<EmailExtractor.Response> responses = EmailExtractor.extractEmails(requests);

        // Assert that the response contains no emails
        System.assertEquals(0, responses[0].emails.size());
    }

    @isTest
    static void testExtractEmails_edgeCaseDomains() {
        // Test case with edge-case domains
        EmailExtractor.Request request = new EmailExtractor.Request();
        request.inputString = 'Use the alias at admin@mail.server.info or feedback@company.travel';
        
        List<EmailExtractor.Request> requests = new List<EmailExtractor.Request>{request};
        
        List<EmailExtractor.Response> responses = EmailExtractor.extractEmails(requests);

        // Assert that the response contains both emails
        System.assertEquals(2, responses[0].emails.size());
        System.assertEquals('admin@mail.server.info', responses[0].emails[0]);
        System.assertEquals('feedback@company.travel', responses[0].emails[1]);
    }

    @isTest
    static void testExtractEmails_emptyString() {
        // Test case with an empty string
        EmailExtractor.Request request = new EmailExtractor.Request();
        request.inputString = '';
        
        List<EmailExtractor.Request> requests = new List<EmailExtractor.Request>{request};
        
        List<EmailExtractor.Response> responses = EmailExtractor.extractEmails(requests);

        // Assert that the response contains no emails
        System.assertEquals(0, responses[0].emails.size());
    }
}