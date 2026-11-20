/// One In Sync prompt. Both partners pick a choice privately; a match scores.
class InSyncQuestion {
  const InSyncQuestion(this.prompt, this.choices, {this.personal = false});

  final String prompt;
  final List<String> choices;

  /// The first two choices are "Me" and "You", which point at different
  /// people depending on who answers. Partners who agree pick opposite
  /// buttons, so these are compared by the person they point to.
  final bool personal;

  Map<String, Object?> toJson() => {
        'prompt': prompt,
        'choices': choices,
        'personal': personal,
      };
}

/// The starter deck. A question's id is its index, so only append new
/// questions at the end; reordering would change ids mid-game.
const List<InSyncQuestion> inSyncQuestions = [
  InSyncQuestion('Ideal date night?', [
    'Cook together',
    'Fancy dinner',
    'Movie in',
    'Night out',
  ]),
  InSyncQuestion('Perfect holiday?', [
    'Beach',
    'Mountains',
    'Big city',
    'Road trip',
  ]),
  InSyncQuestion('Lazy Sunday morning?', [
    'Sleep in',
    'Big breakfast',
    'Early walk',
    'Coffee and phones',
  ]),
  InSyncQuestion(
      'Who is the better cook?',
      [
        'Me',
        'You',
        'Equally bad',
      ],
      personal: true),
  InSyncQuestion(
      'Who falls asleep first on a video call?',
      [
        'Me',
        'You',
        'We both fight it',
      ],
      personal: true),
  InSyncQuestion('Best way to say sorry?', [
    'Words',
    'A hug',
    'Food',
    'A small gift',
  ]),
  InSyncQuestion('Our dream home is…', [
    'City apartment',
    'House with a garden',
    'Cabin in the woods',
    'By the sea',
  ]),
  InSyncQuestion('Pick a superpower for us', [
    'Teleporting',
    'Reading minds',
    'Pausing time',
    'Flying',
  ]),
  InSyncQuestion(
      'Who would survive longer in a zombie film?',
      [
        'Me',
        'You',
        'Neither of us',
      ],
      personal: true),
  InSyncQuestion('Favorite way to stay in touch?', [
    'Video call',
    'Voice notes',
    'Texting all day',
    'Long phone calls',
  ]),
  InSyncQuestion('First thing to do when we see each other again?', [
    'Long hug',
    'Eat somewhere good',
    'Just talk',
    'Sleep',
  ]),
  InSyncQuestion(
      'Who is more likely to cry at a movie?',
      [
        'Me',
        'You',
        'Both, every time',
      ],
      personal: true),
  InSyncQuestion('Coffee or tea?', ['Coffee', 'Tea', 'Neither']),
  InSyncQuestion('Morning person or night owl?', [
    'Morning person',
    'Night owl',
    'Depends on the day',
  ]),
  InSyncQuestion('Pick a pet for our future home', [
    'Dog',
    'Cat',
    'Something unusual',
    'No pets',
  ]),
  InSyncQuestion(
      'Who plans the trips?',
      [
        'Me',
        'You',
        'Nobody, we wing it',
      ],
      personal: true),
  InSyncQuestion('Best season?', ['Spring', 'Summer', 'Autumn', 'Winter']),
  InSyncQuestion('Who is more stubborn?', ['Me', 'You', 'Tie'], personal: true),
  InSyncQuestion('Perfect birthday?', [
    'Big party',
    'Quiet dinner for two',
    'Surprise trip',
    'Day in bed',
  ]),
  InSyncQuestion(
      'Who texts back faster?',
      [
        'Me',
        'You',
        'Equally slow',
      ],
      personal: true),
  InSyncQuestion('Our couple theme song would be…', [
    'A slow love song',
    'Something upbeat',
    'A cheesy classic',
    'An inside joke',
  ]),
  InSyncQuestion('Best snack for a movie night?', [
    'Popcorn',
    'Chocolate',
    'Chips',
    'Ice cream',
  ]),
  InSyncQuestion('If we won the lottery, first thing we do?', [
    'Move in together',
    'Travel the world',
    'Buy a house',
    'Quit our jobs',
  ]),
  InSyncQuestion(
      'Who is the bigger drama queen when sick?',
      [
        'Me',
        'You',
        'Both of us',
      ],
      personal: true),
  InSyncQuestion('Favorite kind of gift to get?', [
    'Something handmade',
    'Something useful',
    'An experience',
    'A surprise',
  ]),
  InSyncQuestion('Our first trip together should be…', [
    'Somewhere warm',
    'Somewhere snowy',
    'A new country',
    'A city break',
  ]),
  InSyncQuestion(
      'Who would win at a board game?',
      [
        'Me',
        'You',
        "We'd never finish",
      ],
      personal: true),
  InSyncQuestion('Ideal weekend together?', [
    'Adventure outside',
    'Home and cozy',
    'Seeing friends',
    'A mix',
  ]),
  InSyncQuestion('Which matters most in love?', [
    'Trust',
    'Laughter',
    'Communication',
    'Patience',
  ]),
  InSyncQuestion(
      'Who says "I love you" more?',
      [
        'Me',
        'You',
        'About the same',
      ],
      personal: true),
  InSyncQuestion('Dream wedding?', [
    'Small and simple',
    'Big party',
    'Elope somewhere',
    'Not for us',
  ]),
  InSyncQuestion(
      'Who spends more time picking what to watch?',
      [
        'Me',
        'You',
        'We both scroll forever',
      ],
      personal: true),
  InSyncQuestion('Favorite cuisine?', [
    'Italian',
    'Asian',
    'Mexican',
    'Home cooking',
  ]),
  InSyncQuestion(
      'Who is the bigger romantic?',
      [
        'Me',
        'You',
        'Tie',
      ],
      personal: true),
  InSyncQuestion('Best way to spend a call together?', [
    'Watch something',
    'Play a game',
    'Just talk',
    'Fall asleep on it',
  ]),
  InSyncQuestion('Sunrise or sunset?', ['Sunrise', 'Sunset']),
  InSyncQuestion(
      'Who is more likely to get lost?',
      [
        'Me',
        'You',
        'Both, with the map open',
      ],
      personal: true),
  InSyncQuestion('Our future kitchen has a…', [
    'Huge oven',
    'Fancy coffee machine',
    'Big table',
    'Takeaway menus',
  ]),
  InSyncQuestion('Pick a date activity', [
    'Museum',
    'Hiking',
    'Cooking class',
    'Karaoke',
  ]),
  InSyncQuestion(
      'Who would forget an anniversary?',
      [
        'Me',
        'You',
        'Neither of us',
      ],
      personal: true),
  InSyncQuestion('Mountains or ocean?', ['Mountains', 'Ocean']),
  InSyncQuestion(
      'Who is better at saving money?',
      [
        'Me',
        'You',
        'Neither',
      ],
      personal: true),
  InSyncQuestion('Our love language is mostly…', [
    'Words',
    'Time together',
    'Touch',
    'Gifts',
    'Doing things',
  ]),
  InSyncQuestion(
      'Who hogs the blanket?',
      [
        'Me',
        'You',
        'Both, a battle',
      ],
      personal: true),
  InSyncQuestion('Best part of long distance?', [
    'Reunions',
    'Talking more',
    'Missing each other',
    'Nothing!',
  ]),
  InSyncQuestion('Which would you rather give up?', [
    'Social media',
    'Coffee',
    'Dessert',
    'Streaming',
  ]),
  InSyncQuestion(
      'Who would be the better parent?',
      [
        'Me',
        'You',
        'We make a team',
      ],
      personal: true),
  InSyncQuestion('Rainy day plan?', ['Movies', 'Baking', 'Board games', 'Nap']),
  InSyncQuestion(
      'Who apologizes first after a fight?',
      [
        'Me',
        'You',
        'Whoever is hungry first',
      ],
      personal: true),
  InSyncQuestion(
      'Where should we live in ten years?',
      [
        'Where I am',
        'Where you are',
        'Somewhere new together',
      ],
      personal: true),

  // ----- Added in the second batch (ids 50+). Append only. -----
  InSyncQuestion(
      'Who is the funnier one?',
      [
        'Me',
        'You',
        'We only laugh at each other',
      ],
      personal: true),
  InSyncQuestion('Best long-distance surprise?', [
    'A letter in the mail',
    'Food delivered',
    'A surprise visit',
    'A playlist',
  ]),
  InSyncQuestion(
      'Who checks the other\'s location more?',
      [
        'Me',
        'You',
        'Neither of us',
      ],
      personal: true),
  InSyncQuestion('Pizza topping we agree on?', [
    'Pepperoni',
    'Just cheese',
    'Pineapple',
    'Veggies',
  ]),
  InSyncQuestion(
      'Who would win an argument about directions?',
      [
        'Me',
        'You',
        'The GPS',
      ],
      personal: true),
  InSyncQuestion('Our perfect road trip snack?', [
    'Chips',
    'Candy',
    'Fruit',
    'Gas station mystery food',
  ]),
  InSyncQuestion('Time zone struggle we feel most?', [
    'Missing good nights',
    'Odd call times',
    'Weekends not lining up',
    'We manage fine',
  ]),
  InSyncQuestion('Who is messier?', ['Me', 'You', 'Equally messy'],
      personal: true),
  InSyncQuestion('Dream double date with…', [
    'Our best friends',
    'Our parents',
    'A famous couple',
    'Nobody, just us',
  ]),
  InSyncQuestion('Which would we be in a heist film?', [
    'The planners',
    'The getaway drivers',
    'The ones who get caught',
    'The ones who fall in love',
  ]),
  InSyncQuestion(
      'Who would spend all our money first?',
      [
        'Me',
        'You',
        'Together, on food',
      ],
      personal: true),
  InSyncQuestion('Best thing to do on a video call date?', [
    'Cook the same meal',
    'Watch a movie together',
    'Play an online game',
    'Go for a "walk"',
  ]),
  InSyncQuestion('Favorite kind of message to get?', [
    'Good morning text',
    'Random photo',
    'Voice note',
    'A meme',
  ]),
  InSyncQuestion('Who is more jealous?', ['Me', 'You', 'Neither of us'],
      personal: true),
  InSyncQuestion('Cats or dogs?', ['Cats', 'Dogs', 'Both', 'Neither']),
  InSyncQuestion('Our ideal anniversary?', [
    'Somewhere we have never been',
    'Where we first met',
    'A cozy night in',
    'A big celebration',
  ]),
  InSyncQuestion(
      'Who would survive longer on a desert island?',
      [
        'Me',
        'You',
        'Only together',
      ],
      personal: true),
  InSyncQuestion('Favorite way to end the day?', [
    'Call before bed',
    'Goodnight text',
    'Falling asleep on a call',
    'Watching the same show',
  ]),
  InSyncQuestion('Breakfast for dinner?', [
    'Yes, always',
    'Only pancakes',
    'Weird but fine',
    'Never',
  ]),
  InSyncQuestion(
      'Who takes longer to get ready?',
      [
        'Me',
        'You',
        'Both, we are always late',
      ],
      personal: true),
  InSyncQuestion('Which movie genre do we pick together?', [
    'Comedy',
    'Romance',
    'Horror',
    'Action',
  ]),
  InSyncQuestion('If we started a business, it would be…', [
    'A cafe',
    'A bookshop',
    'An online store',
    'A travel company',
  ]),
  InSyncQuestion(
      'Who remembers the small details?',
      [
        'Me',
        'You',
        'We both forget',
      ],
      personal: true),
  InSyncQuestion('Our biggest shared guilty pleasure?', [
    'Reality TV',
    'Junk food',
    'Online shopping',
    'Staying up too late',
  ]),
  InSyncQuestion('Best place for our first kiss after a long time apart?', [
    'At the airport',
    'At the door',
    'Somewhere scenic',
    'Anywhere, right away',
  ]),
  InSyncQuestion(
      'Who sings louder in the car?',
      [
        'Me',
        'You',
        'Both, badly',
      ],
      personal: true),
  InSyncQuestion('Summer night plan?', [
    'Stargazing',
    'Late dinner outside',
    'Beach walk',
    'Air conditioning',
  ]),
  InSyncQuestion('What do we argue about most?', [
    'Food choices',
    'Time zones',
    'Who misses who more',
    'Nothing, we are perfect',
  ]),
  InSyncQuestion(
      'Who would be more nervous meeting the parents?',
      [
        'Me',
        'You',
        'Both, very',
      ],
      personal: true),
  InSyncQuestion('Our dream car for a road trip?', [
    'Camper van',
    'Convertible',
    'Old classic',
    'Whatever is cheapest',
  ]),
  InSyncQuestion('Which countdown matters most?', [
    'Days until we meet',
    'Days until we live together',
    'Days until our next trip',
    'Days until the weekend',
  ]),
  InSyncQuestion(
      'Who is the better gift giver?',
      [
        'Me',
        'You',
        'Tie',
      ],
      personal: true),
  InSyncQuestion('Pick our couple sport', [
    'Tennis',
    'Swimming',
    'Cycling',
    'Couch sitting',
  ]),
  InSyncQuestion('Sweet or savory?', ['Sweet', 'Savory', 'Both at once']),
  InSyncQuestion(
      'Who would win a staring contest?',
      [
        'Me',
        'You',
        'We would both laugh',
      ],
      personal: true),
  InSyncQuestion('Best thing about the other\'s city?', [
    'The food',
    'The people',
    'The views',
    'You live there',
  ]),
  InSyncQuestion('Our house rule on phones at dinner?', [
    'No phones',
    'Phones are fine',
    'Only for photos',
    'Depends on the dinner',
  ]),
  InSyncQuestion(
      'Who gets hangry faster?',
      [
        'Me',
        'You',
        'Both, keep snacks close',
      ],
      personal: true),
  InSyncQuestion('Ideal number of kids someday?', [
    'None',
    'One',
    'Two',
    'A whole team',
  ]),
  InSyncQuestion('Which decade would we live in?', [
    'The 70s',
    'The 80s',
    'The 90s',
    'Right now',
  ]),
  InSyncQuestion(
      'Who is more likely to start a new hobby and quit?',
      [
        'Me',
        'You',
        'Both, every month',
      ],
      personal: true),
  InSyncQuestion('Favorite thing to share a photo of?', [
    'Food',
    'The sky',
    'Our faces',
    'Random funny things',
  ]),
  InSyncQuestion('Camping or hotel?', [
    'Camping',
    'Hotel',
    'Cabin, a bit of both',
  ]),
  InSyncQuestion(
      'Who would win at trivia night?',
      [
        'Me',
        'You',
        'Only as a team',
      ],
      personal: true),
  InSyncQuestion('Perfect playlist for a call?', [
    'Old favorites',
    'Something new',
    'Our song on repeat',
    'No music, just us',
  ]),
  InSyncQuestion('How do we fix a bad day?', [
    'Talk it out',
    'Distract with something fun',
    'Order food',
    'Just listen',
  ]),
  InSyncQuestion('Who is more organized?', ['Me', 'You', 'Neither of us'],
      personal: true),
  InSyncQuestion('Where would we go for a year abroad?', [
    'Japan',
    'Italy',
    'Somewhere tropical',
    'Somewhere with snow',
  ]),
  InSyncQuestion('Our celebration drink?', [
    'Champagne',
    'Cocktails',
    'Hot chocolate',
    'Bubble tea',
  ]),
  InSyncQuestion(
      'Who would move for the other first?',
      [
        'Me',
        'You',
        'We meet in the middle',
      ],
      personal: true),
];
