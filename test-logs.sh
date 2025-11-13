#!/usr/bin/env bash
# Test script to send logs to OTEL collector and verify they reach Loki

set -e

echo "📤 Sending test log to OTEL Collector..."
TIMESTAMP=$(date +%s)000000000
TEST_ID="test-$(date +%s)"

curl -s -X POST http://localhost:4318/v1/logs \
  -H "Content-Type: application/json" \
  -d "{
    \"resourceLogs\": [{
      \"resource\": {
        \"attributes\": [{
          \"key\": \"service.name\",
          \"value\": {\"stringValue\": \"log-test\"}
        }]
      },
      \"scopeLogs\": [{
        \"scope\": {
          \"name\": \"test\"
        },
        \"logRecords\": [{
          \"timeUnixNano\": \"$TIMESTAMP\",
          \"severityText\": \"INFO\",
          \"body\": {
            \"stringValue\": \"Test log: $TEST_ID - $(date)\"
          }
        }]
      }]
    }]
  }" > /dev/null

echo "✅ Log sent successfully!"
echo ""
echo "🔍 To verify in Grafana:"
echo "   1. Open: http://localhost:3000"
echo "   2. Go to Explore (compass icon on left)"
echo "   3. Select 'Loki' datasource"
echo "   4. Run query: {service_name=\"log-test\"}"
echo ""
echo "   Or click this link:"
echo "   http://localhost:3000/explore?left=%7B%22datasource%22:%22Loki%22,%22queries%22:%5B%7B%22refId%22:%22A%22,%22expr%22:%22%7Bservice_name%3D%5C%22log-test%5C%22%7D%22%7D%5D%7D"
echo ""
echo "📊 You should see: Test log: $TEST_ID"
