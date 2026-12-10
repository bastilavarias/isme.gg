import re
import sqlite3
import unittest
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[1] / 'android/app/src/main/java/gg/isme/tv/UserLibrary.java'


class ProfileSchemaTests(unittest.TestCase):
    def test_same_media_in_two_profiles_and_scoped_delete(self):
        source = SOURCE.read_text(encoding='utf-8')
        db = sqlite3.connect(':memory:')
        try:
            for ddl in re.findall(r'db\.execSQL\("(CREATE (?:TABLE|(?:UNIQUE )?INDEX)[^"]+)"\)', source):
                db.execute(ddl)
            for profile in ['a', 'b']:
                db.execute('INSERT INTO bookmarks VALUES (?, ?, ?, ?, ?, ?)', (profile, 'imdb:tt1234567', 'movie', 1, 1, '{}'))
                db.execute('INSERT INTO watch_history VALUES (?, ?, ?, ?, ?, ?)', (profile, 'imdb:tt1234567', 12, 90, 1, '{}'))
            for table in ['bookmarks', 'watch_history']:
                self.assertEqual(db.execute(f'SELECT COUNT(*) FROM {table}').fetchone()[0], 2)
                self.assertIn(f'db.delete("{table}", "profile_id=?"', source)
                db.execute(f'DELETE FROM {table} WHERE profile_id=?', ('a',))
                self.assertEqual(db.execute(f'SELECT profile_id FROM {table}').fetchall(), [('b',)])
        finally:
            db.close()


if __name__ == '__main__':
    unittest.main()
