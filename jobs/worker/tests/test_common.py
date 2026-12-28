import unittest
from datetime import timedelta

from common import retry_delay


class RetryDelayTest(unittest.TestCase):
    def test_doubles_up_to_one_hour(self):
        expected = {1: 1, 2: 2, 3: 4, 6: 32, 7: 60, 8: 60, 10_000: 60}
        for attempt, minutes in expected.items():
            with self.subTest(attempt):
                self.assertEqual(timedelta(minutes=minutes), retry_delay(attempt))


if __name__ == "__main__":
    unittest.main()
