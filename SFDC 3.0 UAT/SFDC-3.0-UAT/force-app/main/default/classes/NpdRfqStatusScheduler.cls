// NpdRfqStatusScheduler: daily trigger for the SAP NPD RFQ status sync (NpdRfqStatusBatch).
// The batch runs 20 Opportunities per execute: one CPI call with 20 IT_FILTER items (one SAP round trip).
// Schedule once (anonymous Apex):  NpdRfqStatusScheduler.scheduleDaily();
// The job runs as the user who schedules it: use a System Administrator or the integration user,
// otherwise the NPD_Stage_Locked_To_SAP validation rule rejects the stage updates.
public with sharing class NpdRfqStatusScheduler implements Schedulable {

    public static final Integer BATCH_SIZE = 20;
    public static final String CRON_DAILY = '0 0 2 * * ?';
    public static final String JOB_NAME = 'NPD RFQ Status Sync (daily)';

    public void execute(SchedulableContext sc) {
        Database.executeBatch(new NpdRfqStatusBatch(), BATCH_SIZE);
    }

    // Schedules the sync every day at 02:00 (org time zone of the scheduling user); returns the CronTrigger Id.
    public static String scheduleDaily() {
        return System.schedule(JOB_NAME, CRON_DAILY, new NpdRfqStatusScheduler());
    }
}